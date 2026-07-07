require "option_parser"
require "../pack"
require "../contamination"
require "./init"

module Packsmith
  module Commands
    # packsmith verify <pack-dir>
    #
    # Re-checks everything from disk, trusting nothing:
    #   - manifest parses and validates (exit 1)
    #   - every file-table hash / byte count / record count matches (exit 6)
    #   - every JSONL record parses into its typed schema (exit 1)
    #   - split separation + contamination guard re-run (exit 5)
    class Verify
      def self.run(args : Array(String)) : Int32
        jaccard = ContaminationGuard::DEFAULT_JACCARD_THRESHOLD
        parser = OptionParser.new do |p|
          p.banner = "usage: packsmith verify <pack-dir>"
          p.on("--jaccard-threshold F", "contamination n-gram threshold (default #{jaccard})") { |v| jaccard = v.to_f }
          p.invalid_option { |flag| raise UsageError.new("unknown option #{flag}") }
        end
        rest = Init.parse(parser, args)
        pack_dir = rest.first? || raise UsageError.new(parser.to_s.lines.first.to_s.lchop("usage: "))

        pack = Pack.new(pack_dir)
        manifest = pack.manifest.validate!
        STDERR.puts "manifest: ok (#{manifest.pack.id} v#{manifest.pack.version}, format #{manifest.format_version})"

        raise ValidationError.new("manifest has an empty file table — run `packsmith build` first") if manifest.files.empty?
        mismatches = manifest.verify_files(pack.dir)
        unless mismatches.empty?
          mismatches.each { |m| STDERR.puts "hash mismatch: #{m}" }
          raise HashMismatchError.new("#{mismatches.size} file(s) drifted from the manifest", mismatches)
        end
        STDERR.puts "hashes: ok (#{manifest.files.size} files)"

        train_items = read_validated(pack, "generated/train.jsonl")
        valid_items = read_validated(pack, "generated/valid.jsonl")
        eval_items = pack.read_eval_items.map do |item|
          begin
            item.validate!
          rescue ex : GenerationSchemaError
            raise ValidationError.new("eval/questions.jsonl: #{ex.message}")
          end
        end
        STDERR.puts "records: ok (#{train_items.size} train / #{valid_items.size} valid / #{eval_items.size} eval)"

        assignments = pack.assignments
        ContaminationGuard.new(jaccard).check!(train_items + valid_items, eval_items, assignments)
        STDERR.puts "contamination guard: clean"

        STDERR.puts "verify: PASS"
        ExitCode::OK
      end

      private def self.read_validated(pack : Pack, relative : String) : Array(TrainingItem)
        pack.read_training_items(relative).map do |item|
          begin
            item.validate!
          rescue ex : GenerationSchemaError
            raise ValidationError.new("#{relative}: #{ex.message}")
          end
        end
      end
    end
  end
end
