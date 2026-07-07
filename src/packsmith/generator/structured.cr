require "llamero"
require "../records"
require "../source_unit"
require "../errors"

module Packsmith
  module Generator
    # Draft shapes the generator model fills in. These are Llamero
    # BaseGrammar subclasses: the JSON schema is generated Crystal-side,
    # injected into the prompt (native path) or sent as a strict schema
    # (OpenAI/Anthropic API path), and the reply is parsed into these types.
    # This is schema-prompted generation + typed validation, NOT
    # grammar-constrained decoding.
    class TrainingDraft < Llamero::BaseGrammar
      property instruction : String = ""
      property output : String = ""
      property question_type : String = "concept"
      property difficulty : String = "basic"

      def initialize
      end
    end

    class EvalDraft < Llamero::BaseGrammar
      property question : String = ""
      property choices : Array(String) = [] of String
      property answer : String = ""
      property rationale : String = ""
      property answer_quote : String = ""

      def initialize
      end
    end

    # Structured-model generation: one source unit in, typed records out.
    # Train and eval use SEPARATE prompts and SEPARATE schemas (risk-1
    # mitigation: the eval must not just mirror the training style).
    #
    # Every draft is validated Crystal-side; drafts that fail validation or
    # answerability (the answer_quote must actually appear in the unit) are
    # rejected and logged. A run where everything is rejected exits 4.
    class Structured
      TRAIN_SYSTEM = "You write fine-tuning examples from documentation excerpts. " \
                     "Every fact in your output must come from the excerpt. Reply as JSON matching the schema."
      EVAL_SYSTEM = "You write exam questions from documentation excerpts. The question must be answerable " \
                    "ONLY from the excerpt, with exactly four answer choices of which exactly one is correct. " \
                    "Set answer to the letter A, B, C or D and quote the sentence that proves it in answer_quote. " \
                    "Reply as JSON matching the schema."

      # Backends: a native session (real MLX or MockBridge) or a Llamero API
      # client. Union dispatch keeps chat_structured's generics happy.
      alias ApiClient = Llamero::OpenAIClient | Llamero::AnthropicClient | Llamero::GroqClient | Llamero::OpenRouterClient

      getter pack_name : String
      getter model_label : String
      getter temperature : Float64
      getter log : Array(String)

      @session : Llamero::Native::ModelSession?
      @client : ApiClient?
      @client_model : String?

      def initialize(@pack_name : String, session : Llamero::Native::ModelSession, @model_label : String,
                     @temperature : Float64 = 0.0)
        @session = session
        @client = nil
        @client_model = nil
        @log = [] of String
      end

      def initialize(@pack_name : String, client : ApiClient, model : String, @temperature : Float64 = 0.0)
        @session = nil
        @client = client
        @client_model = model
        @model_label = model
        @log = [] of String
      end

      # Parses a --generator spec into a backend.
      #
      #   mock                — MockBridge session (specs, CI plumbing tests)
      #   mlx:<model-id>      — native MLX session (exit 3 without the dylib)
      #   openai:<model>      — Llamero API client (needs OPENAI_API_KEY)
      #   anthropic:<model>   — Llamero API client (needs ANTHROPIC_API_KEY)
      #   groq:<model> / openrouter:<model>
      def self.build(pack_name : String, generator_spec : String, temperature : Float64 = 0.0) : Structured
        provider, _, model = generator_spec.partition(':')
        case provider
        when "mock"
          bridge = Llamero::Native::MockBridge.new
          runtime = Llamero::Native::MLXRuntime.new(model_id: model.empty? ? "mock-model" : model, bridge: bridge)
          session = runtime.start_session
          session.load_model
          new(pack_name, session, "mock", temperature)
        when "mlx"
          raise UsageError.new("mlx generator needs a model id (mlx:<model-id>)") if model.empty?
          bridge = Llamero::Native::Bridge.auto
          unless bridge.real?
            raise MissingRuntimeError.new(
              "generator 'mlx:#{model}' requested but the native MLX bridge dylib is not built " \
              "(see llamero native/llamero-mlx/build.sh)")
          end
          runtime = Llamero::Native::MLXRuntime.new(model_id: model, bridge: bridge)
          session = runtime.start_session
          session.load_model
          new(pack_name, session, model, temperature)
        when "openai"
          require_key("OPENAI_API_KEY", provider)
          new(pack_name, Llamero::OpenAIClient.new, model_or_usage(model, provider), temperature)
        when "anthropic"
          require_key("ANTHROPIC_API_KEY", provider)
          new(pack_name, Llamero::AnthropicClient.new, model_or_usage(model, provider), temperature)
        when "groq"
          require_key("GROQ_API_KEY", provider)
          new(pack_name, Llamero::GroqClient.new, model_or_usage(model, provider), temperature)
        when "openrouter"
          require_key("OPENROUTER_API_KEY", provider)
          new(pack_name, Llamero::OpenRouterClient.new, model_or_usage(model, provider), temperature)
        else
          raise UsageError.new(
            "unknown generator #{generator_spec.inspect} (expected mock, mlx:<id>, openai:<model>, " \
            "anthropic:<model>, groq:<model> or openrouter:<model>)")
        end
      end

      # Training examples for one train/valid unit.
      def training_items(unit : SourceUnit, per_unit : Int32 = 2) : Array(TrainingItem)
        items = [] of TrainingItem
        per_unit.times do |index|
          prompt = String.build do |text|
            text << "Documentation excerpt from \"" << unit.section << "\" (" << @pack_name << "):\n\n"
            text << unit.text << "\n\n"
            text << "Write instruction-following training example #" << (index + 1)
            text << " grounded ONLY in this excerpt. Vary the angle from any previous example. "
            text << "question_type must be one of: " << QUESTION_TYPES.join(", ")
            text << ". difficulty must be one of: " << DIFFICULTIES.join(", ") << "."
          end
          draft = ask(TRAIN_SYSTEM, prompt, TrainingDraft)
          next unless draft
          begin
            items << TrainingItem.new(
              instruction: draft.instruction,
              output: draft.output,
              source_unit_ids: [unit.id],
              question_type: draft.question_type.strip.downcase,
              difficulty: draft.difficulty.strip.downcase,
            ).validate!
            @log << %({"unit":"#{unit.id}","kind":"train","accepted":true})
          rescue ex : GenerationSchemaError
            @log << %({"unit":"#{unit.id}","kind":"train","accepted":false,"reason":#{ex.message.to_json}})
          end
        end
        items
      end

      # Held-out eval questions for one EVAL unit (separate prompt+schema).
      def eval_items(unit : SourceUnit, per_unit : Int32 = 1) : Array(EvalItem)
        items = [] of EvalItem
        per_unit.times do |index|
          prompt = String.build do |text|
            text << "Documentation excerpt from \"" << unit.section << "\" (" << @pack_name << "):\n\n"
            text << unit.text << "\n\n"
            text << "Write held-out exam question #" << (index + 1) << " for this excerpt."
          end
          draft = ask(EVAL_SYSTEM, prompt, EvalDraft)
          next unless draft
          item = validate_eval_draft(draft, unit, index)
          if item
            items << item
            @log << %({"unit":"#{unit.id}","kind":"eval","accepted":true})
          end
        end
        items
      end

      private def validate_eval_draft(draft : EvalDraft, unit : SourceUnit, index : Int32) : EvalItem?
        answer = draft.answer.strip.upcase
        begin
          item = EvalItem.new(
            id: "eval_" + Normalize.sha256("#{unit.id}:structured:#{index}")[0, 12],
            question: draft.question,
            answer: answer,
            source_unit_ids: [unit.id],
            probe_type: "mc",
            choices: draft.choices,
            rationale: draft.rationale,
            answer_quote: draft.answer_quote,
          ).validate!
          # Answerability check: the quoted proof must actually appear in
          # the source unit, or the question is hallucinated.
          unless unit.normalized_text.includes?(Normalize.text(draft.answer_quote))
            @log << %({"unit":"#{unit.id}","kind":"eval","accepted":false,"reason":"answer_quote not found in source unit"})
            return nil
          end
          item
        rescue ex : GenerationSchemaError
          @log << %({"unit":"#{unit.id}","kind":"eval","accepted":false,"reason":#{ex.message.to_json}})
          nil
        end
      end

      private def ask(system : String, prompt : String, klass : T.class) : T? forall T
        messages = [Llamero::Message.system(system), Llamero::Message.user(prompt)]
        if session = @session
          response = session.chat_structured(messages, klass, temperature: @temperature.to_f32)
          response.parsed
        elsif client = @client
          response = client.chat_structured(messages, klass, model: @client_model, temperature: @temperature.to_f32)
          response.parsed
        else
          raise MissingRuntimeError.new("structured generator has no backend")
        end
      rescue ex : Llamero::Native::StructuredParseError
        @log << %({"kind":"draft","accepted":false,"reason":#{"structured parse failed: #{ex.message}".to_json}})
        nil
      end

      private def self.require_key(env_var : String, provider : String) : Nil
        return if ENV[env_var]?.presence
        raise MissingRuntimeError.new("generator '#{provider}' needs #{env_var} in the environment")
      end

      private def self.model_or_usage(model : String, provider : String) : String
        raise UsageError.new("#{provider} generator needs a model (#{provider}:<model>)") if model.empty?
        model
      end
    end
  end
end
