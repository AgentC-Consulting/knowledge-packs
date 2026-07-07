require "json"

module Packsmith
  module Eval
    # The eval report artifact (reports/*.eval.json). Per-item records are
    # part of the published artifact, not just aggregates — counts before
    # percentages, invalid rate reported separately.
    class Report
      include JSON::Serializable

      property pack_id : String
      property pack_version : String
      property model : String
      @[JSON::Field(emit_null: true)]
      property adapter : String?
      property runtime : String
      property temperature : Float64
      property eval_hash : String
      property started_at : String
      property finished_at : String = ""
      property summary : Summary
      property by_type : Hash(String, TypeSummary)
      property items : Array(ItemResult)

      class Summary
        include JSON::Serializable
        property total : Int32 = 0
        property correct : Int32 = 0
        property accuracy : Float64 = 0.0
        property invalid : Int32 = 0

        def initialize
        end
      end

      class TypeSummary
        include JSON::Serializable
        property total : Int32 = 0
        property correct : Int32 = 0
        property invalid : Int32 = 0

        def initialize
        end
      end

      class ItemResult
        include JSON::Serializable
        property id : String
        property probe_type : String
        property expected : String
        property observed : String
        property correct : Bool
        property invalid : Bool
        property retries : Int32

        def initialize(@id, @probe_type, @expected, @observed, @correct, @invalid, @retries)
        end
      end

      def initialize(@pack_id, @pack_version, @model, @adapter, @runtime, @temperature, @eval_hash, @started_at)
        @summary = Summary.new
        @by_type = {} of String => TypeSummary
        @items = [] of ItemResult
      end

      def record(result : ItemResult) : Nil
        @items << result
        @summary.total += 1
        @summary.correct += 1 if result.correct
        @summary.invalid += 1 if result.invalid
        type_summary = (@by_type[result.probe_type] ||= TypeSummary.new)
        type_summary.total += 1
        type_summary.correct += 1 if result.correct
        type_summary.invalid += 1 if result.invalid
      end

      def finalize! : self
        @summary.accuracy = @summary.total.zero? ? 0.0 : (@summary.correct.to_f / @summary.total).round(4)
        @finished_at = Time.utc.to_rfc3339
        self
      end

      # Counts first, percentage second — small-n percentage theater is
      # against house rules.
      def human_summary : String
        "#{summary.correct}/#{summary.total} correct" \
        " (accuracy #{(summary.accuracy * 100).round(1)}%, #{summary.invalid} invalid)"
      end
    end
  end
end
