require "./records"
require "./source_unit"
require "./splitter"
require "./normalize"

module Packsmith
  # The fail-closed contamination guard. Runs at build time (before any
  # output is finalized) and again on `packsmith verify`.
  #
  # Checks, in order:
  #   1. unit-ID exclusion — train items may cite only train/valid units,
  #      eval items only eval units
  #   2. duplicate-question detection — no eval question may equal a train
  #      instruction under text normalization
  #   3. verbatim-overlap — no eval question/answer text may appear verbatim
  #      inside any train output (or vice versa)
  #   4. n-gram Jaccard similarity between eval items and train items above
  #      `jaccard_threshold` (word 5-grams)
  #
  # Any violation raises ContaminationError (exit code 5). There is no
  # "warn" mode by design.
  class ContaminationGuard
    DEFAULT_JACCARD_THRESHOLD = 0.35
    NGRAM_SIZE                =    5

    getter jaccard_threshold : Float64

    def initialize(@jaccard_threshold : Float64 = DEFAULT_JACCARD_THRESHOLD)
    end

    def check(train_items : Array(TrainingItem),
              eval_items : Array(EvalItem),
              assignments : Hash(String, Split)) : Array(String)
      violations = [] of String
      violations.concat(check_unit_exclusion(train_items, eval_items, assignments))
      violations.concat(check_duplicate_questions(train_items, eval_items))
      violations.concat(check_verbatim_overlap(train_items, eval_items))
      violations.concat(check_jaccard(train_items, eval_items))
      violations
    end

    def check!(train_items : Array(TrainingItem),
               eval_items : Array(EvalItem),
               assignments : Hash(String, Split)) : Nil
      violations = check(train_items, eval_items, assignments)
      return if violations.empty?
      raise ContaminationError.new(
        "contamination guard failed with #{violations.size} violation(s)", violations)
    end

    private def check_unit_exclusion(train_items, eval_items, assignments) : Array(String)
      violations = [] of String
      train_items.each_with_index do |item, index|
        item.source_unit_ids.each do |unit_id|
          split = assignments[unit_id]?
          if split.nil?
            violations << "train[#{index}] cites unknown source unit #{unit_id}"
          elsif split == Split::Eval
            violations << "train[#{index}] cites EVAL source unit #{unit_id}"
          end
        end
      end
      eval_items.each do |item|
        item.source_unit_ids.each do |unit_id|
          split = assignments[unit_id]?
          if split.nil?
            violations << "eval #{item.id} cites unknown source unit #{unit_id}"
          elsif split != Split::Eval
            violations << "eval #{item.id} cites #{split.to_s.upcase} source unit #{unit_id}"
          end
        end
      end
      violations
    end

    private def check_duplicate_questions(train_items, eval_items) : Array(String)
      violations = [] of String
      train_questions = {} of String => Int32
      train_items.each_with_index do |item, index|
        train_questions[Normalize.text(item.instruction)] = index
      end
      eval_items.each do |item|
        if index = train_questions[Normalize.text(item.question)]?
          violations << "eval #{item.id} duplicates train[#{index}] question text"
        end
      end
      violations
    end

    private def check_verbatim_overlap(train_items, eval_items) : Array(String)
      violations = [] of String
      train_blobs = train_items.map { |t| Normalize.text(t.instruction + " " + t.output) }
      eval_items.each do |item|
        needles = [item.answer_quote, item.answer]
          .map { |s| Normalize.text(s) }
          .reject { |s| s.size < 40 } # short identifiers legitimately recur
        needles.each do |needle|
          train_blobs.each_with_index do |blob, index|
            if blob.includes?(needle)
              violations << "eval #{item.id} answer text appears verbatim in train[#{index}]"
            end
          end
        end
      end
      violations
    end

    private def check_jaccard(train_items, eval_items) : Array(String)
      violations = [] of String
      train_grams = train_items.map { |t| Normalize.ngrams(t.instruction + " " + t.output, NGRAM_SIZE) }
      eval_items.each do |item|
        grams = Normalize.ngrams(item.question + " " + item.answer_quote, NGRAM_SIZE)
        next if grams.empty?
        train_grams.each_with_index do |tg, index|
          similarity = Normalize.jaccard(grams, tg)
          if similarity >= @jaccard_threshold
            violations << "eval #{item.id} vs train[#{index}]: #{NGRAM_SIZE}-gram Jaccard #{similarity.round(3)} >= #{@jaccard_threshold}"
          end
        end
      end
      violations
    end
  end
end
