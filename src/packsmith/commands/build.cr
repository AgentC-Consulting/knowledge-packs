require "option_parser"
require "../pack"
require "../contamination"
require "../emit"
require "../generator/deterministic"
require "../generator/structured"
require "./init"

module Packsmith
  module Commands
    # packsmith build <pack-dir> [--mode deterministic|structured-model] [...]
    #
    # Pipeline (split BEFORE generate, always):
    #   1. chunk curated sources into units, write sources/source_index.jsonl
    #   2. deterministic split by source-unit hash
    #   3. generate train/valid items from train/valid units, eval items from
    #      eval units only
    #   4. fail-closed contamination guard (exit 5 on any violation)
    #   5. emit JSONL + generation log, update manifest file table
    class Build
      def self.run(args : Array(String)) : Int32
        mode = ""
        generator_spec = ""
        train_count : Int32? = nil
        eval_count : Int32? = nil
        temperature = 0.0
        seed : Int64? = nil
        jaccard = ContaminationGuard::DEFAULT_JACCARD_THRESHOLD
        per_unit_train = 2

        parser = OptionParser.new do |p|
          p.banner = "usage: packsmith build <pack-dir> [options]"
          p.on("--mode MODE", "deterministic | structured-model (default: manifest value)") { |v| mode = v }
          p.on("--generator SPEC", "mock | mlx:<id> | openai:<m> | anthropic:<m> | groq:<m> | openrouter:<m>") { |v| generator_spec = v }
          p.on("--train-count N", "cap training items") { |v| train_count = v.to_i }
          p.on("--eval-count N", "cap eval items") { |v| eval_count = v.to_i }
          p.on("--per-unit-train N", "structured mode: examples per train unit (default 2)") { |v| per_unit_train = v.to_i }
          p.on("--temperature T", "generator temperature (default 0)") { |v| temperature = v.to_f }
          p.on("--seed N", "generation seed (default: manifest value)") { |v| seed = v.to_i64 }
          p.on("--jaccard-threshold F", "contamination n-gram threshold (default #{jaccard})") { |v| jaccard = v.to_f }
          p.invalid_option { |flag| raise UsageError.new("unknown option #{flag}") }
        end
        rest = Init.parse(parser, args)
        pack_dir = rest.first? || raise UsageError.new(parser.to_s.lines.first.to_s.lchop("usage: "))

        pack = Pack.new(pack_dir)
        manifest = pack.manifest.validate!
        mode = manifest.generation.mode if mode.empty?
        unless %w[deterministic structured-model].includes?(mode)
          raise UsageError.new("--mode must be deterministic or structured-model")
        end
        if mode == "structured-model" && generator_spec.empty?
          raise UsageError.new("--generator is required for --mode structured-model")
        end
        # (copy out of the closured var so the nil-union narrows)
        chosen_seed = seed
        use_seed = chosen_seed.nil? ? manifest.generation.seed : chosen_seed

        # 1-2: chunk + split
        units = pack.curated_units
        pack.write_source_index(units)
        buckets = pack.splitter.split(units)
        assignments = {} of String => Split
        buckets.each { |split, split_units| split_units.each { |u| assignments[u.id] = split } }
        STDERR.puts "source units: #{units.size} " \
                    "(train #{buckets[Split::Train].size} / valid #{buckets[Split::Valid].size} / eval #{buckets[Split::Eval].size})"
        if buckets[Split::Eval].empty?
          raise ValidationError.new(
            "split produced 0 eval units — add more curated sources or adjust ratios; " \
            "a pack without a held-out eval set cannot make any claim")
        end

        # 3: generate
        log_lines = [] of String
        train_items, valid_items, eval_items =
          case mode
          when "deterministic"
            generate_deterministic(pack, buckets, units, use_seed, train_count, eval_count, log_lines)
          else
            generate_structured(pack, buckets, generator_spec, temperature, per_unit_train,
              train_count, eval_count, log_lines)
          end

        if train_items.empty?
          raise GenerationSchemaError.new("generation produced 0 valid training items")
        end
        if eval_items.empty?
          raise GenerationSchemaError.new("generation produced 0 valid eval items")
        end

        # 4: contamination guard — fail closed BEFORE finalizing outputs
        guard = ContaminationGuard.new(jaccard)
        guard.check!(train_items + valid_items, eval_items, assignments)
        STDERR.puts "contamination guard: clean " \
                    "(#{train_items.size + valid_items.size} train/valid items vs #{eval_items.size} eval items)"

        # 5: emit
        Emit.write_training(pack.path("generated"), "train", train_items)
        Emit.write_training(pack.path("generated"), "valid", valid_items)
        Emit.write_eval(pack.path("eval"), eval_items)
        Emit.write_jsonl(pack.path("generated/generation_log.jsonl"), log_lines)

        manifest.generation.mode = mode
        manifest.generation.seed = use_seed
        manifest.generation.temperature = temperature
        unless generator_spec.empty?
          manifest.generation.generator_model = generator_spec
        end
        manifest.save(pack.dir)
        pack.update_manifest_files!

        STDERR.puts "built #{manifest.pack.id} v#{manifest.pack.version}: " \
                    "#{train_items.size} train / #{valid_items.size} valid / #{eval_items.size} eval items"
        ExitCode::OK
      end

      private def self.generate_deterministic(pack, buckets, units, seed, train_count, eval_count, log_lines)
        generator = Generator::Deterministic.new(pack.manifest.pack.name, seed)
        train_items = generator.training_items(buckets[Split::Train], train_count)
        valid_items = generator.training_items(buckets[Split::Valid])
        eval_items = generator.eval_items(buckets[Split::Eval], units, eval_count)
        stamp = Time.utc.to_rfc3339
        (train_items + valid_items).each do |item|
          log_lines << %({"ts":"#{stamp}","mode":"deterministic","kind":"train","units":#{item.source_unit_ids.to_json},"seed":#{seed},"accepted":true})
        end
        eval_items.each do |item|
          log_lines << %({"ts":"#{stamp}","mode":"deterministic","kind":"eval","id":"#{item.id}","units":#{item.source_unit_ids.to_json},"seed":#{seed},"accepted":true})
        end
        {train_items, valid_items, eval_items}
      end

      private def self.generate_structured(pack, buckets, generator_spec, temperature, per_unit_train,
                                           train_count, eval_count, log_lines)
        generator = Generator::Structured.build(pack.manifest.pack.name, generator_spec, temperature)
        train_items = [] of TrainingItem
        valid_items = [] of TrainingItem
        eval_items = [] of EvalItem

        buckets[Split::Train].sort_by(&.id).each do |unit|
          break if train_count && train_items.size >= train_count
          train_items.concat(generator.training_items(unit, per_unit_train))
        end
        train_items = train_items.first(train_count.not_nil!) if train_count

        buckets[Split::Valid].sort_by(&.id).each do |unit|
          valid_items.concat(generator.training_items(unit, 1))
        end

        buckets[Split::Eval].sort_by(&.id).each do |unit|
          break if eval_count && eval_items.size >= eval_count
          eval_items.concat(generator.eval_items(unit, 1))
        end
        eval_items = eval_items.first(eval_count.not_nil!) if eval_count

        stamp = Time.utc.to_rfc3339
        generator.log.each do |entry|
          log_lines << %({"ts":"#{stamp}","mode":"structured-model","model":#{generator.model_label.to_json},"temperature":#{temperature},"entry":#{entry}})
        end
        {train_items, valid_items, eval_items}
      end
    end
  end
end
