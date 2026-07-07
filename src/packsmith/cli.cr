require "./version"
require "./errors"
require "./commands/init"
require "./commands/build"
require "./commands/verify"
require "./commands/eval"
require "./commands/diff"
require "./commands/train"

module Packsmith
  module CLI
    USAGE = <<-USAGE
      packsmith #{VERSION} — build, verify and prove knowledge packs

      usage: packsmith <command> [args]

      commands:
        init    <dir> --id ID --name NAME   create a new pack skeleton
        build   <dir> [--mode ...]          chunk, split, generate, guard, emit
        verify  <dir>                       re-check hashes, schemas, contamination
        eval    <dir> --model M [...]       run the held-out eval set, write report JSON
        diff    <base> <adapter> [...]      compare two eval reports (CI assertion)
        train   <dir> --base M [...]        wrap scripts/train_mlx.sh (measured recipe)

      exit codes:
        0 ok, 1 validation/threshold, 2 usage, 3 missing runtime/model,
        4 generation schema failure, 5 contamination guard, 6 hash mismatch
      USAGE

    def self.run(argv : Array(String)) : Nil
      exit(dispatch(argv))
    end

    def self.dispatch(argv : Array(String)) : Int32
      command = argv.first?
      rest = argv.size > 1 ? argv[1..] : [] of String

      case command
      when "init"   then Commands::Init.run(rest)
      when "build"  then Commands::Build.run(rest)
      when "verify" then Commands::Verify.run(rest)
      when "eval"   then Commands::EvalCommand.run(rest)
      when "diff"   then Commands::DiffCommand.run(rest)
      when "train"  then Commands::Train.run(rest)
      when "version", "--version", "-v"
        STDOUT.puts "packsmith #{VERSION} (knowledge-pack format #{FORMAT_VERSION})"
        ExitCode::OK
      when nil, "help", "--help", "-h"
        STDERR.puts USAGE
        command.nil? ? ExitCode::USAGE : ExitCode::OK
      else
        STDERR.puts "packsmith: unknown command #{command.inspect}"
        STDERR.puts USAGE
        ExitCode::USAGE
      end
    rescue ex : Packsmith::ContaminationError
      STDERR.puts "packsmith: #{ex.message}"
      ex.violations.each { |v| STDERR.puts "  - #{v}" }
      ex.exit_code
    rescue ex : Packsmith::HashMismatchError
      STDERR.puts "packsmith: #{ex.message}"
      ex.mismatches.each { |m| STDERR.puts "  - #{m}" }
      ex.exit_code
    rescue ex : Packsmith::Error
      STDERR.puts "packsmith: #{ex.message}"
      ex.exit_code
    rescue ex : Llamero::Native::NativeError
      # model unavailable, bridge missing, load failure, ...
      STDERR.puts "packsmith: model runtime error: #{ex.message}"
      ExitCode::MISSING_RUNTIME
    rescue ex : Llamero::APIError
      STDERR.puts "packsmith: provider API error: #{ex.message}"
      ExitCode::MISSING_RUNTIME
    end
  end
end
