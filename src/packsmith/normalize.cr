require "digest/sha256"

module Packsmith
  # Text normalization used for provenance hashing, duplicate detection and
  # exact-recall scoring. Deterministic and dependency-free on purpose.
  module Normalize
    # Lowercase, strip markdown emphasis/backticks, collapse all whitespace.
    def self.text(input : String) : String
      input
        .downcase
        .gsub(/[`*_>#]/, ' ')
        .gsub(/\s+/, " ")
        .strip
    end

    # Normalization for exact-recall answers: keep code punctuation
    # (`::`, `.`, `-`, `_`) because identifiers are the whole point,
    # but be forgiving about case, whitespace and trailing periods.
    def self.answer(input : String) : String
      input
        .downcase
        .gsub(/[`"']/, "")
        .gsub(/\s+/, " ")
        .strip
        .rstrip('.')
    end

    def self.sha256(input : String) : String
      Digest::SHA256.hexdigest(input)
    end

    # Word n-grams over normalized text (used by the contamination guard).
    def self.ngrams(input : String, n : Int32 = 5) : Set(String)
      words = text(input).split(' ')
      return Set(String).new if words.size < n
      set = Set(String).new
      (0..words.size - n).each do |i|
        set << words[i, n].join(' ')
      end
      set
    end

    def self.jaccard(a : Set(String), b : Set(String)) : Float64
      return 0.0 if a.empty? || b.empty?
      inter = (a & b).size
      union = (a | b).size
      union.zero? ? 0.0 : inter.to_f / union
    end
  end
end
