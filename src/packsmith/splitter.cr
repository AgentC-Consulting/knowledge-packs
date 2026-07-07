require "digest/sha256"
require "./source_unit"

module Packsmith
  enum Split
    Train
    Valid
    Eval
  end

  # Deterministic split-BEFORE-generate assignment by source-unit hash.
  #
  # Each unit's bucket is a pure function of (salt, unit id): stable across
  # runs, machines and Crystal versions. Changing the salt reshuffles the
  # whole split, which is exactly what a `pack.version` bump wants.
  class Splitter
    getter salt : String
    getter train_ratio : Float64
    getter valid_ratio : Float64
    getter eval_ratio : Float64

    def initialize(@salt : String, @train_ratio : Float64 = 0.8, @valid_ratio : Float64 = 0.1, @eval_ratio : Float64 = 0.1)
      total = @train_ratio + @valid_ratio + @eval_ratio
      unless (total - 1.0).abs < 1e-9
        raise ValidationError.new("split ratios must sum to 1.0 (got #{total})")
      end
    end

    def assign(unit_id : String) : Split
      digest = Digest::SHA256.digest("#{@salt}:#{unit_id}")
      value = 0_u64
      digest.to_slice[0, 8].each { |byte| value = (value << 8) | byte }
      fraction = value.to_f64 / UInt64::MAX.to_f64
      if fraction < @train_ratio
        Split::Train
      elsif fraction < @train_ratio + @valid_ratio
        Split::Valid
      else
        Split::Eval
      end
    end

    def split(units : Array(SourceUnit)) : Hash(Split, Array(SourceUnit))
      result = Hash(Split, Array(SourceUnit)).new
      Split.each { |split| result[split] = [] of SourceUnit }
      units.each { |unit| result[assign(unit.id)] << unit }
      result
    end
  end
end
