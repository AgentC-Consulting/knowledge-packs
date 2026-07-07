require "json"
require "./eval/report"
require "./errors"

module Packsmith
  # Compares two eval reports (base vs adapter). `--fail-below-delta` turns
  # "did it actually learn?" into a CI assertion: exit 1 when the accuracy
  # delta comes in under the threshold.
  class Diff
    include JSON::Serializable

    property pack_id : String
    property pack_version : String
    property eval_hash : String
    property base : Side
    property adapter : Side
    property delta_accuracy : Float64
    property delta_correct : Int32
    property fail_below_delta : Float64?
    property passed : Bool

    class Side
      include JSON::Serializable
      property report : String
      property model : String
      @[JSON::Field(emit_null: true)]
      property adapter : String?
      property total : Int32
      property correct : Int32
      property accuracy : Float64
      property invalid : Int32

      def initialize(path : String, source : Eval::Report)
        @report = path
        @model = source.model
        @adapter = source.adapter
        @total = source.summary.total
        @correct = source.summary.correct
        @accuracy = source.summary.accuracy
        @invalid = source.summary.invalid
      end
    end

    def initialize(base_path : String, base_report : Eval::Report,
                   adapter_path : String, adapter_report : Eval::Report,
                   @fail_below_delta : Float64? = nil)
      unless base_report.eval_hash == adapter_report.eval_hash
        raise ValidationError.new(
          "eval_hash mismatch: reports were produced from different eval sets " \
          "(#{base_report.eval_hash[0, 12]}… vs #{adapter_report.eval_hash[0, 12]}…)")
      end
      @pack_id = base_report.pack_id
      @pack_version = base_report.pack_version
      @eval_hash = base_report.eval_hash
      @base = Side.new(base_path, base_report)
      @adapter = Side.new(adapter_path, adapter_report)
      @delta_accuracy = (adapter_report.summary.accuracy - base_report.summary.accuracy).round(4)
      @delta_correct = adapter_report.summary.correct - base_report.summary.correct
      @passed = @fail_below_delta.nil? || @delta_accuracy >= @fail_below_delta.not_nil!
    end

    def self.load_report(path : String) : Eval::Report
      raise ValidationError.new("report not found: #{path}") unless File.exists?(path)
      Eval::Report.from_json(File.read(path))
    rescue ex : JSON::ParseException | JSON::SerializableError
      raise ValidationError.new("report #{path} is not a valid eval report: #{ex.message}")
    end

    def human_summary : String
      "base #{base.correct}/#{base.total} -> adapter #{adapter.correct}/#{adapter.total} " \
      "(delta #{delta_accuracy >= 0 ? "+" : ""}#{(delta_accuracy * 100).round(1)} points)" +
        (fail_below_delta ? (passed ? " PASS" : " FAIL (< #{fail_below_delta})") : "")
    end
  end
end
