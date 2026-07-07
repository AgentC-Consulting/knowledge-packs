require "option_parser"
require "../pack"
require "./init"

module Packsmith
  module Commands
    # packsmith train <pack-dir> --base <model-id> [--iters N] [--lr F] [--out DIR]
    #
    # Thin wrapper around scripts/train_mlx.sh (the measured mlx_lm path).
    # Records the training config next to the adapter so (pack id+version,
    # base model, training config) stay together — an adapter is a
    # downstream artifact and never bumps pack.version.
    #
    # Defaults are the MEASURED starting point for SmolLM-135M on an M1 Max
    # (300 iters, lr 1e-4 — see the README appendix), not universal truths.
    class Train
      DEFAULT_ITERS      = 300
      DEFAULT_LR         = "1e-4"
      DEFAULT_BATCH_SIZE = 2
      DEFAULT_NUM_LAYERS = 8

      def self.run(args : Array(String)) : Int32
        base = ""
        iters = DEFAULT_ITERS
        lr = DEFAULT_LR
        batch_size = DEFAULT_BATCH_SIZE
        num_layers = DEFAULT_NUM_LAYERS
        out_dir : String? = nil

        parser = OptionParser.new do |p|
          p.banner = "usage: packsmith train <pack-dir> --base MODEL [options]"
          p.on("--base MODEL", "base model id, e.g. mlx-community/SmolLM-135M-Instruct-4bit") { |v| base = v }
          p.on("--iters N", "training iterations (default #{DEFAULT_ITERS})") { |v| iters = v.to_i }
          p.on("--lr LR", "learning rate (default #{DEFAULT_LR}; mlx_lm's default 1e-5 is the " \
                          "documented silent-failure case)") { |v| lr = v }
          p.on("--batch-size N", "default #{DEFAULT_BATCH_SIZE}") { |v| batch_size = v.to_i }
          p.on("--num-layers N", "LoRA layers (default #{DEFAULT_NUM_LAYERS})") { |v| num_layers = v.to_i }
          p.on("--out DIR", "adapter output dir (default artifacts/adapters/<base-basename>)") { |v| out_dir = v }
          p.invalid_option { |flag| raise UsageError.new("unknown option #{flag}") }
        end
        rest = Init.parse(parser, args)
        pack_dir = rest.first? || raise UsageError.new(parser.to_s.lines.first.to_s.lchop("usage: "))
        raise UsageError.new("--base is required") if base.empty?

        pack = Pack.new(pack_dir)
        manifest = pack.manifest.validate!
        data_dir = pack.path("generated/formats/mlx")
        unless File.exists?(File.join(data_dir, "train.jsonl"))
          raise ValidationError.new("no generated/formats/mlx/train.jsonl — run `packsmith build` first")
        end

        script = find_script
        chosen_out = out_dir # copy out of the closured var so the nil-union narrows
        adapter_dir = File.expand_path(chosen_out || File.join("artifacts", "adapters", File.basename(base)), pack.dir)
        Dir.mkdir_p(adapter_dir)

        config = {
          "pack_id"       => JSON::Any.new(manifest.pack.id),
          "pack_version"  => JSON::Any.new(manifest.pack.version),
          "base_model"    => JSON::Any.new(base),
          "trainer"       => JSON::Any.new("mlx-lm"),
          "iters"         => JSON::Any.new(iters.to_i64),
          "learning_rate" => JSON::Any.new(lr),
          "batch_size"    => JSON::Any.new(batch_size.to_i64),
          "num_layers"    => JSON::Any.new(num_layers.to_i64),
          "data_dir"      => JSON::Any.new(data_dir),
          "started_at"    => JSON::Any.new(Time.utc.to_rfc3339),
        }
        File.write(File.join(adapter_dir, "training_config.json"), JSON::Any.new(config).to_pretty_json + "\n")

        STDERR.puts "training #{base} on #{data_dir} (iters #{iters}, lr #{lr}) -> #{adapter_dir}"
        status = Process.run(
          script,
          [base, data_dir, adapter_dir, iters.to_s, lr, batch_size.to_s, num_layers.to_s],
          output: STDERR, error: STDERR)
        unless status.success?
          raise MissingRuntimeError.new("train_mlx.sh exited #{status.exit_code} — see output above")
        end

        STDERR.puts "adapter written to #{adapter_dir}"
        STDERR.puts "next: packsmith eval #{pack_dir} --model #{base} --adapter #{adapter_dir} --out reports/adapter.eval.json"
        ExitCode::OK
      end

      # scripts/train_mlx.sh relative to the repo the binary lives in, or on PATH.
      private def self.find_script : String
        candidates = [
          File.expand_path(File.join(File.dirname(Process.executable_path || "."), "..", "scripts", "train_mlx.sh")),
          File.expand_path(File.join(Dir.current, "scripts", "train_mlx.sh")),
        ]
        found = candidates.find { |c| File.exists?(c) }
        found || Process.find_executable("train_mlx.sh") ||
          raise MissingRuntimeError.new("scripts/train_mlx.sh not found (looked in #{candidates.join(", ")})")
      end
    end
  end
end
