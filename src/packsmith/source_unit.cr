require "json"
require "./normalize"

module Packsmith
  # A source unit is the atomic provenance unit of a knowledge pack: one
  # heading-scoped block of curated source material. Splits, generation and
  # the contamination guard all operate on source units, never raw files.
  class SourceUnit
    include JSON::Serializable

    getter id : String
    getter path : String
    getter section : String
    getter raw_sha256 : String
    getter normalized_sha256 : String
    getter bytes : Int32
    getter license : String

    @[JSON::Field(ignore: true)]
    getter text : String = ""

    def initialize(@path : String, @section : String, @text : String, @license : String)
      normalized = Normalize.text(@text)
      @raw_sha256 = Normalize.sha256(@text)
      @normalized_sha256 = Normalize.sha256(normalized)
      @bytes = @text.bytesize
      @id = "u_" + Normalize.sha256("#{@path}\u{0}#{@section}\u{0}#{normalized}")[0, 16]
    end

    def normalized_text : String
      Normalize.text(@text)
    end

    # Fenced code blocks inside the unit, in order.
    def code_blocks : Array(String)
      blocks = [] of String
      current : String::Builder? = nil
      @text.each_line do |line|
        if line.strip.starts_with?("```")
          if current
            blocks << current.to_s.strip
            current = nil
          else
            current = String::Builder.new
          end
        elsif builder = current
          builder << line << "\n"
        end
      end
      blocks
    end

    # Prose with code fences removed, as one whitespace-collapsed string.
    def prose : String
      inside = false
      lines = [] of String
      @text.each_line do |line|
        if line.strip.starts_with?("```")
          inside = !inside
          next
        end
        lines << line unless inside
      end
      lines.join(" ").gsub(/\s+/, " ").strip
    end

    # Naive sentence split over the prose. Good enough for template
    # synthesis; never used for any published claim.
    def sentences : Array(String)
      prose.split(/(?<=[.!?])\s+/).map(&.strip).reject(&.empty?)
    end

    # Inline `code` spans in the prose (deduplicated, in order).
    def inline_code_spans : Array(String)
      seen = Set(String).new
      spans = [] of String
      prose.scan(/`([^`\n]+)`/) do |match|
        span = match[1].strip
        next if span.empty? || seen.includes?(span)
        seen << span
        spans << span
      end
      spans
    end

    # The last segment of the section trail, e.g. "Routes > Resources" -> "Resources"
    def title : String
      section.split(" > ").last? || section
    end
  end
end
