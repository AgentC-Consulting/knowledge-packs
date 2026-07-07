require "option_parser"
require "../diff"
require "./init"

module Packsmith
  module Commands
    # packsmith diff <base.eval.json> <adapter.eval.json> [--out FILE] [--fail-below-delta F]
    #
    # The CI assertion: exits 1 when the accuracy delta is below the
    # threshold, so "the adapter learned nothing" fails the pipeline.
    class DiffCommand
      def self.run(args : Array(String)) : Int32
        out_path : String? = nil
        fail_below : Float64? = nil

        parser = OptionParser.new do |p|
          p.banner = "usage: packsmith diff <base.eval.json> <adapter.eval.json> [options]"
          p.on("--out FILE", "write diff JSON here (default: stdout)") { |v| out_path = v }
          p.on("--fail-below-delta F", "exit 1 unless delta_accuracy >= F") { |v| fail_below = v.to_f }
          p.invalid_option { |flag| raise UsageError.new("unknown option #{flag}") }
        end
        rest = Init.parse(parser, args)
        base_path = rest[0]? || raise UsageError.new(parser.to_s.lines.first.to_s.lchop("usage: "))
        adapter_path = rest[1]? || raise UsageError.new(parser.to_s.lines.first.to_s.lchop("usage: "))

        diff = Diff.new(
          base_path, Diff.load_report(base_path),
          adapter_path, Diff.load_report(adapter_path),
          fail_below)

        json = diff.to_pretty_json + "\n"
        if path = out_path
          Dir.mkdir_p(File.dirname(File.expand_path(path)))
          File.write(path, json)
          STDERR.puts "diff written to #{path}"
        else
          STDOUT.print(json)
        end
        STDERR.puts diff.human_summary

        diff.passed ? ExitCode::OK : ExitCode::VALIDATION
      end
    end
  end
end
