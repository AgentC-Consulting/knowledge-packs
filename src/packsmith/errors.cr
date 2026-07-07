module Packsmith
  # Typed exit codes — the CLI contract. Scripts and CI assert on these.
  module ExitCode
    OK                = 0 # success
    VALIDATION        = 1 # validation or eval-threshold failure
    USAGE             = 2 # bad CLI usage
    MISSING_RUNTIME   = 3 # missing runtime / model / dependency
    GENERATION_SCHEMA = 4 # generation failed schema validation
    CONTAMINATION     = 5 # contamination guard failed
    HASH_MISMATCH     = 6 # hash / provenance mismatch
  end

  class Error < Exception
    def exit_code : Int32
      ExitCode::VALIDATION
    end
  end

  class UsageError < Error
    def exit_code : Int32
      ExitCode::USAGE
    end
  end

  class ValidationError < Error
  end

  class MissingRuntimeError < Error
    def exit_code : Int32
      ExitCode::MISSING_RUNTIME
    end
  end

  class GenerationSchemaError < Error
    def exit_code : Int32
      ExitCode::GENERATION_SCHEMA
    end
  end

  class ContaminationError < Error
    getter violations : Array(String)

    def initialize(message : String, @violations : Array(String) = [] of String)
      super(message)
    end

    def exit_code : Int32
      ExitCode::CONTAMINATION
    end
  end

  class HashMismatchError < Error
    getter mismatches : Array(String)

    def initialize(message : String, @mismatches : Array(String) = [] of String)
      super(message)
    end

    def exit_code : Int32
      ExitCode::HASH_MISMATCH
    end
  end
end
