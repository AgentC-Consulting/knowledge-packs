require "./manifest"
require "./chunker"
require "./splitter"
require "./records"
require "./eval/harness"
require "./normalize"

module Packsmith
  # A knowledge pack directory on disk. The directory is canonical;
  # `name-version.kpack.tar.zst` is transport only.
  class Pack
    TRACKED_FILES = [
      "sources/source_index.jsonl",
      "generated/train.jsonl",
      "generated/valid.jsonl",
      "generated/generation_log.jsonl",
      "generated/formats/mlx/train.jsonl",
      "generated/formats/mlx/valid.jsonl",
      "generated/formats/alpaca/train.jsonl",
      "generated/formats/alpaca/valid.jsonl",
      "generated/formats/sharegpt/train.jsonl",
      "generated/formats/sharegpt/valid.jsonl",
      "eval/questions.jsonl",
      "eval/answer_key.jsonl",
    ]

    getter dir : String

    def initialize(dir : String)
      @dir = File.expand_path(dir)
      raise ValidationError.new("pack directory not found: #{@dir}") unless Dir.exists?(@dir)
    end

    def manifest : Manifest
      @manifest ||= Manifest.load(@dir)
    end

    def reload_manifest! : Manifest
      @manifest = Manifest.load(@dir)
    end

    def path(relative : String) : String
      File.join(@dir, relative)
    end

    # Chunk every curated markdown source into source units, sorted by path
    # then position. Deterministic for a given source tree.
    def curated_units : Array(SourceUnit)
      curated_dir = path("sources/curated")
      raise ValidationError.new("no sources/curated directory in #{@dir}") unless Dir.exists?(curated_dir)
      chunker = Chunker.new
      files = Dir.glob(File.join(curated_dir, "**", "*.md")).sort
      raise ValidationError.new("sources/curated has no .md files") if files.empty?
      files.flat_map do |file|
        relative = file.lchop(@dir).lchop('/')
        chunker.chunk_file(file, manifest.sources.license, relative)
      end
    end

    def splitter : Splitter
      splits = manifest.splits
      Splitter.new(splits.salt, splits.train_ratio, splits.valid_ratio, splits.eval_ratio)
    end

    def write_source_index(units : Array(SourceUnit)) : Nil
      Emit.write_jsonl(path("sources/source_index.jsonl"), units.map(&.to_json))
    end

    def read_training_items(relative : String) : Array(TrainingItem)
      read_jsonl(relative) { |line| TrainingItem.from_json(line) }
    end

    def read_questions : Array(Eval::Question)
      read_jsonl("eval/questions.jsonl") { |line| Eval::Question.from_json(line) }
    end

    def read_answer_keys : Array(Eval::AnswerKey)
      read_jsonl("eval/answer_key.jsonl") { |line| Eval::AnswerKey.from_json(line) }
    end

    # Rebuilds full EvalItems by joining questions.jsonl and answer_key.jsonl
    # (used by verify to re-run the contamination guard from disk).
    def read_eval_items : Array(EvalItem)
      keys = {} of String => JSON::Any
      each_line("eval/answer_key.jsonl") { |line| keys[JSON.parse(line)["id"].as_s] = JSON.parse(line) }
      read_questions.map do |question|
        key = keys[question.id]? || raise ValidationError.new("eval item #{question.id} missing from answer_key.jsonl")
        EvalItem.new(
          id: question.id,
          question: question.question,
          answer: key["answer"].as_s,
          source_unit_ids: key["source_unit_ids"].as_a.map(&.as_s),
          probe_type: question.probe_type,
          choices: question.choices,
          rationale: key["rationale"]?.try(&.as_s) || "",
          answer_quote: key["answer_quote"]?.try(&.as_s) || "",
        )
      end
    end

    # Split assignment for every unit id in the source index.
    def assignments : Hash(String, Split)
      split = splitter
      result = {} of String => Split
      each_line("sources/source_index.jsonl") do |line|
        id = JSON.parse(line)["id"].as_s
        result[id] = split.assign(id)
      end
      result
    end

    # Identity of the eval set — recorded in every report so diff can refuse
    # to compare apples to oranges.
    def eval_hash : String
      questions = File.read(path("eval/questions.jsonl"))
      keys = File.read(path("eval/answer_key.jsonl"))
      Normalize.sha256(questions + keys)
    end

    def update_manifest_files! : Nil
      m = manifest
      m.update_files!(@dir, TRACKED_FILES)
      m.save(@dir)
    end

    private def each_line(relative : String, & : String ->) : Nil
      full = path(relative)
      raise ValidationError.new("missing #{relative} in #{@dir}") unless File.exists?(full)
      File.each_line(full) do |line|
        next if line.strip.empty?
        yield line
      end
    end

    private def read_jsonl(relative : String, & : String -> T) : Array(T) forall T
      items = [] of T
      each_line(relative) do |line|
        begin
          items << yield line
        rescue ex : JSON::ParseException | JSON::SerializableError
          raise ValidationError.new("#{relative}: invalid record: #{ex.message}")
        end
      end
      items
    end
  end
end
