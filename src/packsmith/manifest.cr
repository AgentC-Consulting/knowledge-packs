require "json"
require "./version"
require "./errors"
require "./normalize"

module Packsmith
  # pack.manifest.json — the canonical description of a knowledge pack.
  # JSON (not YAML) because the manifest participates in hashing and,
  # eventually, signing.
  class Manifest
    include JSON::Serializable

    property format : String = Packsmith::FORMAT
    property format_version : String = Packsmith::FORMAT_VERSION
    property pack : PackInfo
    property compatibility : Compatibility
    property sources : SourcesInfo
    property splits : Splits
    property generation : Generation
    property files : Array(FileEntry) = [] of FileEntry
    property signatures : Array(JSON::Any) = [] of JSON::Any

    def initialize(@pack, @compatibility, @sources, @splits, @generation)
    end

    class PackInfo
      include JSON::Serializable
      property id : String
      property name : String
      property version : String
      property description : String
      property category : String

      def initialize(@id, @name, @version, @description, @category)
      end
    end

    class BaseModel
      include JSON::Serializable
      property id : String
      # "tested" = a before/after eval was run against this base on record.
      # "target" = expected to work, not yet measured. Never publish a
      # "tested" role without a checked-in report.
      property role : String
      property adapter_format : String = "mlx-lora"
      property prompt_template : String = "chatml"
      property min_context_tokens : Int32? = nil

      def initialize(@id, @role, @adapter_format = "mlx-lora", @prompt_template = "chatml", @min_context_tokens = nil)
      end
    end

    class Compatibility
      include JSON::Serializable
      property base_models : Array(BaseModel)

      def initialize(@base_models)
      end
    end

    class Attribution
      include JSON::Serializable
      property name : String
      property url : String
      property license : String

      def initialize(@name, @url, @license)
      end
    end

    class SourcesInfo
      include JSON::Serializable
      property license : String
      property attribution : Array(Attribution)
      property index : String = "sources/source_index.jsonl"
      property hash_algorithm : String = "sha256"

      def initialize(@license, @attribution, @index = "sources/source_index.jsonl", @hash_algorithm = "sha256")
      end
    end

    class Splits
      include JSON::Serializable
      property strategy : String = "source-unit-hash"
      property salt : String
      property train_ratio : Float64 = 0.8
      property valid_ratio : Float64 = 0.1
      property eval_ratio : Float64 = 0.1
      property contamination_policy : String = "eval_source_units_excluded_from_train_generation"

      def initialize(@salt, @train_ratio = 0.8, @valid_ratio = 0.1, @eval_ratio = 0.1,
                     @strategy = "source-unit-hash",
                     @contamination_policy = "eval_source_units_excluded_from_train_generation")
      end
    end

    class GenerationSchemas
      include JSON::Serializable
      property training_item : String = "schemas/training_item.v1.json"
      property eval_item : String = "schemas/eval_item.v1.json"

      def initialize(@training_item = "schemas/training_item.v1.json", @eval_item = "schemas/eval_item.v1.json")
      end
    end

    class Generation
      include JSON::Serializable
      property recipe_id : String
      property tool : String = "packsmith"
      property tool_version : String = Packsmith::VERSION
      # "deterministic" (no-model template synthesis; memorization-only
      # quality ceiling) or "structured-model" (Llamero chat_structured with
      # Crystal-side typed validation).
      property mode : String
      @[JSON::Field(emit_null: true)]
      property generator_model : String? = nil
      property temperature : Float64 = 0.0
      property seed : Int64 = 1234
      property schemas : GenerationSchemas = GenerationSchemas.new

      def initialize(@recipe_id, @mode, @generator_model = nil, @temperature = 0.0, @seed = 1234_i64,
                     @tool = "packsmith", @tool_version = Packsmith::VERSION, @schemas = GenerationSchemas.new)
      end
    end

    class FileEntry
      include JSON::Serializable
      property path : String
      property sha256 : String
      property bytes : Int64
      property records : Int64? = nil

      def initialize(@path, @sha256, @bytes, @records = nil)
      end
    end

    def self.load(pack_dir : String) : Manifest
      path = File.join(pack_dir, "pack.manifest.json")
      raise ValidationError.new("no pack.manifest.json in #{pack_dir}") unless File.exists?(path)
      begin
        Manifest.from_json(File.read(path))
      rescue ex : JSON::ParseException | JSON::SerializableError
        raise ValidationError.new("pack.manifest.json is invalid: #{ex.message}")
      end
    end

    def save(pack_dir : String) : Nil
      File.write(File.join(pack_dir, "pack.manifest.json"), to_pretty_json + "\n")
    end

    # Recomputes the manifest file table for the given relative paths.
    def update_files!(pack_dir : String, relative_paths : Array(String)) : Nil
      @files = relative_paths.compact_map do |rel|
        full = File.join(pack_dir, rel)
        next unless File.exists?(full)
        content = File.read(full)
        records = rel.ends_with?(".jsonl") ? content.each_line.count { |l| !l.strip.empty? }.to_i64 : nil
        FileEntry.new(rel, Normalize.sha256(content), content.bytesize.to_i64, records)
      end
    end

    # Recomputes every hash in the file table; returns human-readable
    # mismatch descriptions (empty = clean).
    def verify_files(pack_dir : String) : Array(String)
      mismatches = [] of String
      @files.each do |entry|
        full = File.join(pack_dir, entry.path)
        unless File.exists?(full)
          mismatches << "#{entry.path}: missing"
          next
        end
        content = File.read(full)
        actual = Normalize.sha256(content)
        if actual != entry.sha256
          mismatches << "#{entry.path}: sha256 drifted (manifest #{entry.sha256[0, 12]}…, actual #{actual[0, 12]}…)"
        end
        if content.bytesize.to_i64 != entry.bytes
          mismatches << "#{entry.path}: byte count drifted (manifest #{entry.bytes}, actual #{content.bytesize})"
        end
        if expected_records = entry.records
          actual_records = content.each_line.count { |l| !l.strip.empty? }.to_i64
          if actual_records != expected_records
            mismatches << "#{entry.path}: record count drifted (manifest #{expected_records}, actual #{actual_records})"
          end
        end
      end
      mismatches
    end

    def validate! : self
      raise ValidationError.new("manifest: format must be #{Packsmith::FORMAT}") unless format == Packsmith::FORMAT
      raise ValidationError.new("manifest: pack.id is empty") if pack.id.strip.empty?
      raise ValidationError.new("manifest: pack.version is not semver") unless pack.version =~ /\A\d+\.\d+\.\d+/
      raise ValidationError.new("manifest: format_version is not semver") unless format_version =~ /\A\d+\.\d+\.\d+/
      unless splits.strategy == "source-unit-hash"
        raise ValidationError.new("manifest: unknown split strategy #{splits.strategy.inspect}")
      end
      total = splits.train_ratio + splits.valid_ratio + splits.eval_ratio
      unless (total - 1.0).abs < 1e-9
        raise ValidationError.new("manifest: split ratios must sum to 1.0 (got #{total})")
      end
      compatibility.base_models.each do |bm|
        unless %w[tested target].includes?(bm.role)
          raise ValidationError.new("manifest: base model #{bm.id} role must be tested|target (got #{bm.role.inspect})")
        end
      end
      unless %w[deterministic structured-model].includes?(generation.mode)
        raise ValidationError.new("manifest: generation.mode must be deterministic|structured-model")
      end
      self
    end
  end
end
