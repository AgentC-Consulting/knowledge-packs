require "json"
require "./backend"
require "./report"
require "../records"
require "../normalize"

module Packsmith
  module Eval
    # A question as read back from eval/questions.jsonl (answer-free view).
    class Question
      include JSON::Serializable
      property id : String
      property question : String
      property choices : Array(String)
      property probe_type : String
    end

    # A scoring record from eval/answer_key.jsonl.
    class AnswerKey
      include JSON::Serializable
      property id : String
      property answer : String
      property answer_quote : String = ""
      property probe_type : String
      property answer_regex : String? = nil
    end

    # Runs the eval set against a backend. The SAME harness runs base model
    # and adapter — that symmetry is the whole honesty argument.
    #
    # MC scoring: schema-prompted structured output, Crystal-side typed
    # parse into the MCAnswer enum. Invalid JSON / out-of-set answer gets
    # `max_retries` bounded retries (the retry names the failure and the
    # schema rides along again via chat_structured); still-invalid scores
    # WRONG and is counted in the separately-reported invalid rate.
    #
    # exact_fact / free_recall scoring: temperature-0 generation, normalized
    # exact match (or answer_regex when the key provides one).
    class Harness
      MC_SYSTEM = "You are taking a multiple-choice quiz about documentation you have studied. " \
                  "Choose the single best answer."
      FACT_SYSTEM = "Answer with only the exact value requested — no explanation, no punctuation around it."

      getter max_retries : Int32
      getter temperature : Float64

      def initialize(@backend : SessionBackend, @max_retries : Int32 = 1, @temperature : Float64 = 0.0)
      end

      def run(questions : Array(Question), keys : Array(AnswerKey), report : Report) : Report
        key_map = keys.index_by(&.id)
        questions.each do |question|
          key = key_map[question.id]? || raise ValidationError.new("no answer key for eval item #{question.id}")
          result =
            case question.probe_type
            when "mc"
              run_mc(question, key)
            when "exact_fact", "free_recall"
              run_recall(question, key)
            else
              raise ValidationError.new("unknown probe_type #{question.probe_type.inspect} for #{question.id}")
            end
          report.record(result)
        end
        report.finalize!
      end

      private def run_mc(question : Question, key : AnswerKey) : Report::ItemResult
        prompt = String.build do |text|
          text << question.question << "\n\n"
          question.choices.each_with_index do |choice, index|
            text << MC_LETTERS[index] << ". " << choice << "\n"
          end
        end

        messages = [
          Llamero::Message.system(MC_SYSTEM),
          Llamero::Message.user(prompt),
        ]

        retries = 0
        observed = ""
        invalid = false
        loop do
          begin
            parsed = @backend.structured(messages, MCAnswerResponse, temperature: @temperature)
            observed = parsed.answer.to_s
            break
          rescue ex : Llamero::Native::StructuredParseError
            if retries < @max_retries
              retries += 1
              messages = messages + [
                Llamero::Message.assistant(ex.raw_text),
                Llamero::Message.user(
                  "That output was invalid (#{ex.message}). Reply with JSON matching the schema, " \
                  "with \"answer\" set to exactly one of \"A\", \"B\", \"C\" or \"D\"."),
              ]
            else
              observed = ex.raw_text.gsub(/\s+/, " ").strip[0, 80]
              invalid = true
              break
            end
          end
        end

        correct = !invalid && observed == key.answer
        Report::ItemResult.new(
          id: question.id, probe_type: question.probe_type,
          expected: key.answer, observed: observed,
          correct: correct, invalid: invalid, retries: retries)
      end

      private def run_recall(question : Question, key : AnswerKey) : Report::ItemResult
        messages = [
          Llamero::Message.system(FACT_SYSTEM),
          Llamero::Message.user(question.question),
        ]
        raw = @backend.text(messages, temperature: @temperature)
        observed = raw.strip
        correct =
          if pattern = key.answer_regex
            !!(observed =~ Regex.new(pattern))
          else
            Normalize.answer(observed) == Normalize.answer(key.answer)
          end
        Report::ItemResult.new(
          id: question.id, probe_type: question.probe_type,
          expected: key.answer, observed: observed[0, 200],
          correct: correct, invalid: false, retries: 0)
      end
    end
  end
end
