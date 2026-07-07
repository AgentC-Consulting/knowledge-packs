require "./source_unit"

module Packsmith
  # Splits curated markdown files into heading-scoped source units.
  #
  # Rules:
  # - a new ATX heading (#, ##, ...) starts a new unit
  # - fenced code blocks never split (headings inside fences are content)
  # - units shorter than `min_chars` are merged into the previous unit,
  #   so tiny stub sections do not become their own provenance unit
  class Chunker
    DEFAULT_MIN_CHARS = 120

    getter min_chars : Int32

    def initialize(@min_chars : Int32 = DEFAULT_MIN_CHARS)
    end

    def chunk_file(path : String, license : String, relative_path : String? = nil) : Array(SourceUnit)
      chunk(File.read(path), relative_path || path, license)
    end

    def chunk(markdown : String, path : String, license : String) : Array(SourceUnit)
      sections = [] of {String, String} # {section trail, text}
      trail = [] of {Int32, String}     # [{level, title}]
      current_title = "(preamble)"
      buffer = String::Builder.new
      inside_fence = false

      flush = -> do
        text = buffer.to_s.strip
        buffer = String::Builder.new
        sections << {current_title, text} unless text.empty?
        nil
      end

      markdown.each_line do |line|
        stripped = line.strip
        inside_fence = !inside_fence if stripped.starts_with?("```")

        if !inside_fence && (match = line.match(/\A(\#{1,6})\s+(.+)\z/))
          flush.call
          level = match[1].size
          title = match[2].strip
          trail = trail.reject { |(l, _)| l >= level }
          trail << {level, title}
          current_title = trail.map { |(_, t)| t }.join(" > ")
        else
          buffer << line << "\n"
        end
      end
      flush.call

      merged = [] of {String, String}
      sections.each do |(section, text)|
        if text.size < @min_chars && !merged.empty?
          prev = merged.pop
          merged << {prev[0], prev[1] + "\n\n" + "#{section}: #{text}"}
        else
          merged << {section, text}
        end
      end

      merged.map { |(section, text)| SourceUnit.new(path, section, text, license) }
    end
  end
end
