require "json"
require "./errors"
require "./normalize"

module Packsmith
  # The multiple-choice answer space. Model output is parsed Crystal-side
  # into this enum (`Enum.from_json` — case-insensitive), which is the
  # "typed parse" enforcement: an out-of-set answer raises and, after the
  # bounded retry, scores WRONG. This is schema-prompted generation plus
  # Crystal-side typed validation — NOT grammar-constrained decoding.
  enum MCAnswer
    A
    B
    C
    D
  end

  QUESTION_TYPES = %w[api_usage concept troubleshooting comparison recall]
  DIFFICULTIES   = %w[basic intermediate advanced]
  PROBE_TYPES    = %w[mc free_recall exact_fact]
  MC_LETTERS     = %w[A B C D]

  # One training example (schemas/training_item.v1.json). The JSONL in
  # generated/train.jsonl is the artifact of record; every record cites the
  # source units it was generated from.
  class TrainingItem
    include JSON::Serializable

    property instruction : String
    property input : String
    property output : String
    property source_unit_ids : Array(String)
    property question_type : String
    property difficulty : String

    def initialize(@instruction, @output, @source_unit_ids, @question_type, @difficulty, @input = "")
    end

    def validate! : self
      raise GenerationSchemaError.new("training item: instruction is empty") if instruction.strip.empty?
      raise GenerationSchemaError.new("training item: output is empty") if output.strip.empty?
      raise GenerationSchemaError.new("training item: no source_unit_ids") if source_unit_ids.empty?
      unless QUESTION_TYPES.includes?(question_type)
        raise GenerationSchemaError.new("training item: question_type #{question_type.inspect} not in #{QUESTION_TYPES}")
      end
      unless DIFFICULTIES.includes?(difficulty)
        raise GenerationSchemaError.new("training item: difficulty #{difficulty.inspect} not in #{DIFFICULTIES}")
      end
      self
    end
  end

  # One held-out eval item (schemas/eval_item.v1.json). Stored complete in
  # eval/answer_key.jsonl; eval/questions.jsonl carries the answer-free view
  # that the harness shows the model.
  class EvalItem
    include JSON::Serializable

    property id : String
    property question : String
    property choices : Array(String)
    property answer : String
    property rationale : String
    property source_unit_ids : Array(String)
    property answer_quote : String
    property probe_type : String

    def initialize(@id, @question, @answer, @source_unit_ids, @probe_type,
                   @choices = [] of String, @rationale = "", @answer_quote = "")
    end

    def validate! : self
      raise GenerationSchemaError.new("eval item #{id}: question is empty") if question.strip.empty?
      raise GenerationSchemaError.new("eval item #{id}: answer is empty") if answer.strip.empty?
      raise GenerationSchemaError.new("eval item #{id}: no source_unit_ids") if source_unit_ids.empty?
      unless PROBE_TYPES.includes?(probe_type)
        raise GenerationSchemaError.new("eval item #{id}: probe_type #{probe_type.inspect} not in #{PROBE_TYPES}")
      end
      if probe_type == "mc"
        unless choices.size == 4
          raise GenerationSchemaError.new("eval item #{id}: mc item needs exactly 4 choices (got #{choices.size})")
        end
        unless MC_LETTERS.includes?(answer)
          raise GenerationSchemaError.new("eval item #{id}: mc answer must be one of #{MC_LETTERS} (got #{answer.inspect})")
        end
      end
      self
    end

    # The answer-free record written to eval/questions.jsonl.
    def question_record : String
      JSON.build do |json|
        json.object do
          json.field "id", id
          json.field "question", question
          json.field "choices" { json.array { choices.each { |c| json.string(c) } } }
          json.field "probe_type", probe_type
        end
      end
    end

    # The scoring record written to eval/answer_key.jsonl.
    def key_record : String
      JSON.build do |json|
        json.object do
          json.field "id", id
          json.field "answer", answer
          json.field "rationale", rationale
          json.field "answer_quote", answer_quote
          json.field "probe_type", probe_type
          json.field "source_unit_ids" { json.array { source_unit_ids.each { |u| json.string(u) } } }
        end
      end
    end
  end
end
