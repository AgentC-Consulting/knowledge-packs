require "llamero"
require "../errors"

module Packsmith
  module Eval
    # The typed-parse target for multiple choice. The model is prompted with
    # the JSON schema (schema-injected prompt, NOT grammar-constrained
    # decoding) and its output is parsed Crystal-side; `answer` must land in
    # the MCAnswer enum or the parse raises.
    class MCAnswerResponse < Llamero::BaseGrammar
      property answer : MCAnswer = MCAnswer::A

      def initialize
      end
    end

    # A model the harness can question: wraps a Llamero native ModelSession,
    # which runs against the real MLX bridge or the deterministic MockBridge
    # (specs / CI) with identical code.
    class SessionBackend
      getter session : Llamero::Native::ModelSession
      getter model_id : String

      def initialize(@session, @model_id)
      end

      # Builds a backend for the requested runtime.
      #
      #   runtime "mock" — Llamero MockBridge (deterministic; CI and specs)
      #   runtime "mlx"  — real native bridge; exit 3 when the dylib is absent
      def self.build(model_id : String, runtime : String, adapter : String? = nil) : SessionBackend
        bridge =
          case runtime
          when "mock"
            Llamero::Native::MockBridge.new
          when "mlx"
            candidate = Llamero::Native::Bridge.auto
            unless candidate.real?
              raise MissingRuntimeError.new(
                "runtime 'mlx' requested but the native MLX bridge dylib is not built " \
                "(see llamero native/llamero-mlx/build.sh). Use --runtime mock for the deterministic bridge.")
            end
            candidate
          else
            raise UsageError.new("unknown runtime #{runtime.inspect} (expected mlx|mock)")
          end

        runtime_handle = Llamero::Native::MLXRuntime.new(model_id: model_id, bridge: bridge)
        session = runtime_handle.start_session
        session.load_model
        if adapter
          register_and_activate(runtime_handle, session, adapter)
        end
        new(session, model_id)
      end

      def structured(messages : Array(Llamero::Message), klass : T.class,
                     temperature : Float64, max_tokens : Int32? = nil) : T forall T
        response = @session.chat_structured(messages, klass, temperature: temperature.to_f32, max_tokens: max_tokens)
        response.parsed || raise Llamero::Native::StructuredParseError.new(
          "structured response missing parsed payload",
          raw_text: response.content, schema_name: klass.name, adapter_stack: nil)
      end

      def text(messages : Array(Llamero::Message), temperature : Float64, max_tokens : Int32? = nil) : String
        @session.chat(messages, temperature: temperature.to_f32, max_tokens: max_tokens).content
      end

      private def self.register_and_activate(runtime_handle, session, adapter_path : String) : Nil
        unless Dir.exists?(adapter_path)
          raise MissingRuntimeError.new("adapter directory not found: #{adapter_path}")
        end
        name = File.basename(adapter_path)
        runtime_handle.adapters.register(name, adapter_path)
        stack = Llamero::Native::AdapterStack.additive([Llamero::Native::AdapterSlot.new(name)])
        session.activate_adapters(stack)
      end
    end
  end
end
