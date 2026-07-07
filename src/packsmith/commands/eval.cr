require "option_parser"
require "../pack"
require "../eval/harness"
require "./init"

module Packsmith
  module Commands
    # packsmith eval <pack-dir> --model <id> [--adapter DIR] [--runtime mlx|mock] [--out FILE]
    #
    # Runs the pack's held-out eval set against a model and writes the
    # report JSON (stdout by default). Base and adapter runs use this same
    # command with the same harness — only --adapter differs.
    class EvalCommand
      def self.run(args : Array(String)) : Int32
        model = ""
        adapter : String? = nil
        runtime = "mlx"
        out_path : String? = nil
        max_retries = 1
        temperature = 0.0

        parser = OptionParser.new do |p|
          p.banner = "usage: packsmith eval <pack-dir> --model MODEL [options]"
          p.on("--model MODEL", "base model id, e.g. mlx-community/SmolLM-135M-Instruct-4bit") { |v| model = v }
          p.on("--adapter DIR", "adapter directory (omit for the base-model run)") { |v| adapter = v }
          p.on("--runtime RUNTIME", "mlx | mock (default mlx)") { |v| runtime = v }
          p.on("--out FILE", "write report JSON here (default: stdout)") { |v| out_path = v }
          p.on("--max-retries N", "bounded retries for invalid structured output (default 1)") { |v| max_retries = v.to_i }
          p.on("--temperature T", "default 0") { |v| temperature = v.to_f }
          p.invalid_option { |flag| raise UsageError.new("unknown option #{flag}") }
        end
        rest = Init.parse(parser, args)
        pack_dir = rest.first? || raise UsageError.new(parser.to_s.lines.first.to_s.lchop("usage: "))
        raise UsageError.new("--model is required") if model.empty?

        pack = Pack.new(pack_dir)
        manifest = pack.manifest.validate!
        questions = pack.read_questions
        keys = pack.read_answer_keys
        raise ValidationError.new("eval set is empty — run `packsmith build` first") if questions.empty?

        backend = Eval::SessionBackend.build(model, runtime, adapter)
        report = Eval::Report.new(
          pack_id: manifest.pack.id,
          pack_version: manifest.pack.version,
          model: model,
          adapter: adapter,
          runtime: runtime,
          temperature: temperature,
          eval_hash: pack.eval_hash,
          started_at: Time.utc.to_rfc3339,
        )

        STDERR.puts "evaluating #{questions.size} items against #{model}#{adapter ? " + #{adapter}" : ""} (#{runtime})"
        harness = Eval::Harness.new(backend, max_retries, temperature)
        harness.run(questions, keys, report)

        json = report.to_pretty_json + "\n"
        if path = out_path
          resolved = File.expand_path(path, pack.dir)
          Dir.mkdir_p(File.dirname(resolved))
          File.write(resolved, json)
          STDERR.puts "report written to #{resolved}"
        else
          STDOUT.print(json)
        end
        STDERR.puts "result: #{report.human_summary}"
        ExitCode::OK
      end
    end
  end
end
