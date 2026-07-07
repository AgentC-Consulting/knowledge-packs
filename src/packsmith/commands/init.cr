require "option_parser"
require "../manifest"
require "../emit"

module Packsmith
  module Commands
    # packsmith init <dir> --id <pack-id> --name <name> [...]
    # Creates the pack layout, a starter manifest and a curated-sources stub.
    class Init
      def self.run(args : Array(String)) : Int32
        id = ""
        name = ""
        description = ""
        category = "software-docs"
        license = "MIT"
        salt = ""
        version = "0.1.0"

        parser = OptionParser.new do |p|
          p.banner = "usage: packsmith init <pack-dir> --id ID --name NAME [options]"
          p.on("--id ID", "pack id, e.g. agentc.amber-framework") { |v| id = v }
          p.on("--name NAME", "human pack name") { |v| name = v }
          p.on("--description TEXT", "one-line description") { |v| description = v }
          p.on("--category CATEGORY", "default: software-docs") { |v| category = v }
          p.on("--license LICENSE", "SPDX id of the SOURCES license (default MIT)") { |v| license = v }
          p.on("--version SEMVER", "pack version (default 0.1.0)") { |v| version = v }
          p.on("--salt SALT", "split salt (default: <id>-<version>)") { |v| salt = v }
          p.invalid_option { |flag| raise UsageError.new("unknown option #{flag}") }
        end
        rest = parse(parser, args)

        dir = rest.first? || raise UsageError.new(parser.to_s.lines.first.to_s.lchop("usage: "))
        raise UsageError.new("--id is required") if id.empty?
        raise UsageError.new("--name is required") if name.empty?
        salt = "#{id}-#{version}" if salt.empty?

        %w[sources/raw sources/curated generated eval reports artifacts/adapters artifacts/fused].each do |sub|
          Dir.mkdir_p(File.join(dir, sub))
        end

        manifest = Manifest.new(
          pack: Manifest::PackInfo.new(id, name, version, description, category),
          compatibility: Manifest::Compatibility.new([
            Manifest::BaseModel.new("mlx-community/SmolLM-135M-Instruct-4bit", "target"),
          ]),
          sources: Manifest::SourcesInfo.new(license, [] of Manifest::Attribution),
          splits: Manifest::Splits.new(salt),
          generation: Manifest::Generation.new(recipe_id: "#{id}.default_docs_qa.v1", mode: "deterministic"),
        )
        manifest.save(dir)

        # .txt on purpose: every .md under sources/curated becomes source
        # units, and this stub must not.
        File.write(File.join(dir, "sources", "curated", "NOTES.txt"),
          "Put the curated markdown source files for this pack here.\n" \
          "Each heading-scoped section of every .md file becomes one source unit.\n")
        File.write(File.join(dir, ".gitignore"), "artifacts/\n")

        STDERR.puts "initialized knowledge pack at #{dir} (id #{id})"
        STDERR.puts "next: add curated markdown under #{dir}/sources/curated, then run `packsmith build #{dir}`"
        ExitCode::OK
      end

      def self.parse(parser : OptionParser, args : Array(String)) : Array(String)
        rest = [] of String
        parser.unknown_args { |before, after| rest = before + after }
        parser.parse(args)
        rest
      rescue ex : OptionParser::Exception
        raise UsageError.new(ex.message || "invalid options")
      end
    end
  end
end
