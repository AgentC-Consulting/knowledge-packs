require "./spec_helper"

describe Packsmith::Generator::Deterministic do
  generator = Packsmith::Generator::Deterministic.new("Widget Docs", 1234_i64)

  it "produces schema-valid training items that cite their unit" do
    units = SpecFixtures.units
    items = generator.training_items(units)
    items.should_not be_empty
    items.each do |item|
      item.validate!
      item.source_unit_ids.size.should eq(1)
      units.map(&.id).should contain(item.source_unit_ids.first)
    end
  end

  it "produces MC eval items with exactly four choices and an in-set answer" do
    units = SpecFixtures.units
    eval_units = [units.find!(&.section.==("Widgets > Installing widgets"))]
    items = generator.eval_items(eval_units, units)
    mc = items.select { |i| i.probe_type == "mc" }
    mc.should_not be_empty
    mc.each do |item|
      item.choices.size.should eq(4)
      Packsmith::MC_LETTERS.should contain(item.answer)
      item.choices.uniq.size.should eq(4)
    end
  end

  it "places the correct answer at the position its letter claims" do
    units = SpecFixtures.units
    eval_units = [units.find!(&.section.==("Widgets > Installing widgets"))]
    items = generator.eval_items(eval_units, units)
    mc = items.select { |i| i.probe_type == "mc" }
    mc.each do |item|
      index = Packsmith::MC_LETTERS.index!(item.answer)
      correct_choice = item.choices[index]
      # the correct choice is either the unit's own title (mc_section) or a
      # term that appears verbatim in the unit (mc_cloze)
      grounded = correct_choice == eval_units.first.title ||
                 eval_units.first.text.downcase.includes?(correct_choice.downcase)
      grounded.should be_true
    end
  end

  it "emits an exact-fact probe from a shell command in the unit" do
    units = SpecFixtures.units
    eval_units = [units.find!(&.section.==("Widgets > Installing widgets"))]
    items = generator.eval_items(eval_units, units)
    fact = items.find { |i| i.probe_type == "exact_fact" }
    fact.should_not be_nil
    fact.not_nil!.answer.should eq("widget install button --version 1.2.0")
  end

  it "only cites eval units in eval items" do
    units = SpecFixtures.units
    eval_units = [units.first]
    items = generator.eval_items(eval_units, units)
    items.each { |item| item.source_unit_ids.should eq([units.first.id]) }
  end

  it "is deterministic for a fixed seed and reshuffles for another" do
    units = SpecFixtures.units
    again = Packsmith::Generator::Deterministic.new("Widget Docs", 1234_i64)
    generator.training_items(units).map(&.instruction).should eq(again.training_items(units).map(&.instruction))

    other_seed = Packsmith::Generator::Deterministic.new("Widget Docs", 999_i64)
    eval_a = generator.eval_items([units.first], units)
    eval_b = other_seed.eval_items([units.first], units)
    eval_a.map(&.id).should_not eq(eval_b.map(&.id)) if eval_a.any? && eval_b.any?
  end

  it "respects the requested count caps" do
    units = SpecFixtures.units
    generator.training_items(units, 3).size.should eq(3)
    generator.eval_items(units, units, 2).size.should be <= 2
  end
end

describe Packsmith::TrainingItem do
  it "rejects out-of-set question types and empty fields" do
    expect_raises(Packsmith::GenerationSchemaError, /question_type/) do
      Packsmith::TrainingItem.new("q", "a", ["u_1"], "poetry", "basic").validate!
    end
    expect_raises(Packsmith::GenerationSchemaError, /instruction is empty/) do
      Packsmith::TrainingItem.new("  ", "a", ["u_1"], "concept", "basic").validate!
    end
    expect_raises(Packsmith::GenerationSchemaError, /no source_unit_ids/) do
      Packsmith::TrainingItem.new("q", "a", [] of String, "concept", "basic").validate!
    end
  end
end

describe Packsmith::EvalItem do
  it "rejects MC items without exactly 4 choices or with out-of-set answers" do
    expect_raises(Packsmith::GenerationSchemaError, /exactly 4 choices/) do
      Packsmith::EvalItem.new(
        id: "e", question: "q?", answer: "A", source_unit_ids: ["u"],
        probe_type: "mc", choices: %w[one two three]).validate!
    end
    expect_raises(Packsmith::GenerationSchemaError, /answer must be one of/) do
      Packsmith::EvalItem.new(
        id: "e", question: "q?", answer: "E", source_unit_ids: ["u"],
        probe_type: "mc", choices: %w[one two three four]).validate!
    end
  end

  it "splits into an answer-free question record and a key record" do
    item = SpecFixtures.mc_item("eval_9", "u_eval")
    question = JSON.parse(item.question_record)
    question["id"].as_s.should eq("eval_9")
    question.as_h.has_key?("answer").should be_false
    question.as_h.has_key?("answer_quote").should be_false
    key = JSON.parse(item.key_record)
    key["answer"].as_s.should eq("B")
    key["source_unit_ids"].as_a.map(&.as_s).should eq(["u_eval"])
  end
end
