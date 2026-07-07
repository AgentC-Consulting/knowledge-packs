require "../records"
require "../source_unit"
require "../splitter"

module Packsmith
  module Generator
    # Deterministic no-model generation: pure template synthesis from source
    # units. Zero cost, runs in CI and offline, and is fully reproducible.
    #
    # Honest quality ceiling (published verbatim in the README): this mode
    # tests memorization and lookup-like recall only — no conceptual
    # synthesis, no troubleshooting judgment. It exists to prove the
    # toolchain runs end-to-end without any model or API key, and to supply
    # exact-recall probes.
    class Deterministic
      MAX_OUTPUT_CHARS   = 500
      MIN_SENTENCE_CHARS =  40
      MAX_SENTENCE_CHARS = 240

      getter pack_name : String
      getter seed : Int64

      def initialize(@pack_name : String, @seed : Int64 = 1234_i64)
      end

      # Training items from train (or valid) units. `all_units` supplies
      # nothing here — train synthesis never sees eval units.
      def training_items(units : Array(SourceUnit), count : Int32? = nil) : Array(TrainingItem)
        items = [] of TrainingItem
        units.sort_by(&.id).each do |unit|
          items.concat(unit_training_items(unit))
        end
        items = items.shuffle(rng("train"))
        count ? items.first(count) : items
      end

      # Eval items from eval units ONLY. Distractors are drawn from
      # `distractor_units` (any split — a section title is not knowledge
      # leakage; the contamination guard still checks the result).
      def eval_items(eval_units : Array(SourceUnit),
                     distractor_units : Array(SourceUnit),
                     count : Int32? = nil) : Array(EvalItem)
        items = [] of EvalItem
        eval_units.sort_by(&.id).each do |unit|
          items.concat(unit_eval_items(unit, distractor_units))
        end
        items = items.shuffle(rng("eval"))
        items = items.first(count) if count
        items
      end

      private def rng(label : String) : Random
        Random.new(@seed &+ Normalize.sha256(label).byte_at(0))
      end

      private def unit_training_items(unit : SourceUnit) : Array(TrainingItem)
        items = [] of TrainingItem

        # T1 — source-grounded flashcard over the section.
        summary = excerpt(unit.prose)
        unless summary.empty?
          items << TrainingItem.new(
            instruction: "You are studying the #{@pack_name} documentation. Summarize what the section \"#{unit.section}\" says.",
            output: summary,
            source_unit_ids: [unit.id],
            question_type: "concept",
            difficulty: "basic",
          ).validate!
        end

        # T2 — section-location recall.
        if sentence = anchor_sentence(unit)
          items << TrainingItem.new(
            instruction: "In the #{@pack_name} documentation, which section covers the following? \"#{sentence}\"",
            output: "That is covered in the section \"#{unit.section}\".",
            source_unit_ids: [unit.id],
            question_type: "recall",
            difficulty: "basic",
          ).validate!
        end

        # T3 — API usage from the first code block.
        if code = unit.code_blocks.first?
          items << TrainingItem.new(
            instruction: "Give the example the #{@pack_name} documentation shows in the section \"#{unit.section}\".",
            output: "```\n#{code}\n```",
            source_unit_ids: [unit.id],
            question_type: "api_usage",
            difficulty: "intermediate",
          ).validate!
        end

        # T4 — term definition from a defining sentence.
        if defining = defining_sentence(unit)
          term, sentence = defining
          items << TrainingItem.new(
            instruction: "According to the #{@pack_name} documentation, what is #{term}?",
            output: sentence,
            source_unit_ids: [unit.id],
            question_type: "concept",
            difficulty: "basic",
          ).validate!
        end

        items
      end

      private def unit_eval_items(unit : SourceUnit, distractor_units : Array(SourceUnit)) : Array(EvalItem)
        items = [] of EvalItem
        siblings = distractor_units.reject { |u| u.id == unit.id }

        # E1 — MC: locate the section a statement comes from.
        if sentence = anchor_sentence(unit)
          titles = sibling_values(siblings.map(&.title), exclude: unit.title)
          if titles.size >= 3
            items << mc_item(
              unit: unit,
              template: "mc_section",
              question: "Which section of the #{@pack_name} documentation contains the following statement? \"#{sentence}\"",
              correct: unit.title,
              distractors: titles.first(3),
              answer_quote: sentence,
            )
          end
        end

        # E2 — MC: cloze a code term out of a sentence.
        if cloze = cloze_candidate(unit)
          term, sentence = cloze
          pool = siblings.flat_map(&.inline_code_spans)
          terms = sibling_values(pool, exclude: term)
          if terms.size >= 3
            blanked = sentence.sub(term, "____")
            items << mc_item(
              unit: unit,
              template: "mc_cloze",
              question: "Fill in the blank from the #{@pack_name} documentation: \"#{blanked}\"",
              correct: term,
              distractors: terms.first(3),
              answer_quote: sentence,
            )
          end
        end

        # E3 — exact-fact probe: the command a section shows.
        if command = command_line(unit)
          items << EvalItem.new(
            id: item_id(unit, "exact_command"),
            question: "In the #{@pack_name} documentation, section \"#{unit.section}\" shows a shell command. " \
                      "Reply with only that exact command.",
            answer: command,
            source_unit_ids: [unit.id],
            probe_type: "exact_fact",
            rationale: "Command shown verbatim in \"#{unit.section}\".",
            answer_quote: command,
          ).validate!
        end

        items
      end

      private def mc_item(unit, template, question, correct, distractors, answer_quote) : EvalItem
        id = item_id(unit, template)
        choices = ([correct] + distractors).shuffle(Random.new(stable_seed(id)))
        answer_index = choices.index!(correct)
        EvalItem.new(
          id: id,
          question: question,
          answer: MC_LETTERS[answer_index],
          source_unit_ids: [unit.id],
          probe_type: "mc",
          choices: choices,
          rationale: "Stated in the source section \"#{unit.section}\".",
          answer_quote: answer_quote,
        ).validate!
      end

      private def item_id(unit : SourceUnit, template : String) : String
        "eval_" + Normalize.sha256("#{unit.id}:#{template}:#{@seed}")[0, 12]
      end

      private def stable_seed(text : String) : Int64
        digest = Normalize.sha256(text)
        digest[0, 15].to_i64(16) &+ @seed
      end

      # First reasonably-sized prose sentence — the unit's "anchor".
      private def anchor_sentence(unit : SourceUnit) : String?
        unit.sentences.find do |s|
          s.size >= MIN_SENTENCE_CHARS && s.size <= MAX_SENTENCE_CHARS && !s.includes?("|")
        end
      end

      # A sentence of the form "<X> is/are ..." where X involves the unit
      # title or an inline code term.
      private def defining_sentence(unit : SourceUnit) : {String, String}?
        unit.sentences.each do |sentence|
          next unless sentence.size >= MIN_SENTENCE_CHARS && sentence.size <= MAX_SENTENCE_CHARS
          next unless sentence =~ /\A(.{2,60}?)\s+(?:is|are)\s+/
          subject = $1.strip
          downcased = subject.downcase
          if downcased.includes?(unit.title.downcase) || unit.inline_code_spans.any? { |c| downcased.includes?(c.downcase) }
            return {subject.gsub(/\A(?:a|an|the)\s+/i, ""), sentence}
          end
        end
        nil
      end

      # A sentence containing exactly one inline code term to blank out.
      private def cloze_candidate(unit : SourceUnit) : {String, String}?
        unit.sentences.each do |sentence|
          next unless sentence.size >= MIN_SENTENCE_CHARS && sentence.size <= MAX_SENTENCE_CHARS
          spans = unit.inline_code_spans.select { |c| c.size >= 3 && sentence.includes?("`#{c}`") }
          if spans.size == 1
            term = spans.first
            return {term, sentence.gsub("`#{term}`", term).gsub('`', "")}
          end
        end
        nil
      end

      # A single-line shell command from the unit's code blocks.
      private def command_line(unit : SourceUnit) : String?
        unit.code_blocks.each do |block|
          lines = block.lines.map(&.strip).reject(&.empty?)
          lines.each do |line|
            if line.starts_with?("$ ")
              command = line.lchop("$ ").strip
              return command if command.size >= 8 && command.size <= 120
            end
          end
        end
        nil
      end

      # Deduplicated distractor values, longest-first for plausibility.
      private def sibling_values(pool : Array(String), exclude : String) : Array(String)
        pool
          .map(&.strip)
          .reject { |v| v.empty? || v.downcase == exclude.downcase }
          .uniq
          .sort_by { |v| {-v.size, v} }
      end

      # Prose excerpt trimmed to a sentence boundary.
      private def excerpt(prose : String) : String
        return prose if prose.size <= MAX_OUTPUT_CHARS
        cut = prose[0, MAX_OUTPUT_CHARS]
        if boundary = cut.rindex(". ")
          cut = cut[0, boundary + 1]
        end
        cut.strip
      end
    end
  end
end
