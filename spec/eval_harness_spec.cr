require "./spec_helper"

private def report_stub : Packsmith::Eval::Report
  Packsmith::Eval::Report.new(
    pack_id: "spec.pack", pack_version: "0.1.0", model: "test-model",
    adapter: nil, runtime: "mock", temperature: 0.0,
    eval_hash: "deadbeef", started_at: Time.utc.to_rfc3339)
end

private def questions_and_keys(items : Array(Packsmith::EvalItem))
  questions = items.map { |i| Packsmith::Eval::Question.from_json(i.question_record) }
  keys = items.map { |i| Packsmith::Eval::AnswerKey.from_json(i.key_record) }
  {questions, keys}
end

describe Packsmith::Eval::Harness do
  it "scores a correct structured MC answer via the typed enum parse" do
    backend = SpecFixtures.mock_backend([%({"answer": "B"})])
    harness = Packsmith::Eval::Harness.new(backend)
    questions, keys = questions_and_keys([SpecFixtures.mc_item("eval_1", "u_eval", answer: "B")])
    report = harness.run(questions, keys, report_stub)
    report.summary.correct.should eq(1)
    report.summary.invalid.should eq(0)
    report.items.first.observed.should eq("B")
  end

  it "scores a wrong-but-valid answer as incorrect, not invalid" do
    backend = SpecFixtures.mock_backend([%({"answer": "D"})])
    harness = Packsmith::Eval::Harness.new(backend)
    questions, keys = questions_and_keys([SpecFixtures.mc_item("eval_1", "u_eval", answer: "B")])
    report = harness.run(questions, keys, report_stub)
    report.summary.correct.should eq(0)
    report.summary.invalid.should eq(0)
    report.items.first.observed.should eq("D")
  end

  it "recovers when the bounded retry produces valid output" do
    backend = SpecFixtures.mock_backend(["not json at all", %({"answer": "B"})])
    harness = Packsmith::Eval::Harness.new(backend, max_retries: 1)
    questions, keys = questions_and_keys([SpecFixtures.mc_item("eval_1", "u_eval", answer: "B")])
    report = harness.run(questions, keys, report_stub)
    report.summary.correct.should eq(1)
    report.summary.invalid.should eq(0)
    report.items.first.retries.should eq(1)
  end

  it "scores still-invalid output as WRONG and reports the invalid rate separately" do
    backend = SpecFixtures.mock_backend(["garbage", "more garbage"])
    harness = Packsmith::Eval::Harness.new(backend, max_retries: 1)
    questions, keys = questions_and_keys([SpecFixtures.mc_item("eval_1", "u_eval", answer: "B")])
    report = harness.run(questions, keys, report_stub)
    report.summary.correct.should eq(0)
    report.summary.invalid.should eq(1)
    report.items.first.correct.should be_false
    report.items.first.retries.should eq(1)
  end

  it "treats an out-of-enum answer as invalid (typed parse, not string trust)" do
    backend = SpecFixtures.mock_backend([%({"answer": "E"}), %({"answer": "F"})])
    harness = Packsmith::Eval::Harness.new(backend, max_retries: 1)
    questions, keys = questions_and_keys([SpecFixtures.mc_item("eval_1", "u_eval", answer: "B")])
    report = harness.run(questions, keys, report_stub)
    report.summary.invalid.should eq(1)
    report.summary.correct.should eq(0)
  end

  it "scores exact-fact probes by normalized exact match" do
    item = Packsmith::EvalItem.new(
      id: "eval_f", question: "Reply with only the install command.",
      answer: "widget install button --version 1.2.0",
      source_unit_ids: ["u_eval"], probe_type: "exact_fact")
    backend = SpecFixtures.mock_backend(["  Widget install button --version 1.2.0.  "])
    harness = Packsmith::Eval::Harness.new(backend)
    questions, keys = questions_and_keys([item])
    report = harness.run(questions, keys, report_stub)
    report.summary.correct.should eq(1)
    report.by_type["exact_fact"].total.should eq(1)
  end

  it "fails an exact-fact probe on a different answer" do
    item = Packsmith::EvalItem.new(
      id: "eval_f", question: "Reply with only the install command.",
      answer: "widget install button --version 1.2.0",
      source_unit_ids: ["u_eval"], probe_type: "exact_fact")
    backend = SpecFixtures.mock_backend(["widget add button"])
    harness = Packsmith::Eval::Harness.new(backend)
    questions, keys = questions_and_keys([item])
    report = harness.run(questions, keys, report_stub)
    report.summary.correct.should eq(0)
    report.summary.invalid.should eq(0)
  end

  it "aggregates by probe type and computes accuracy" do
    items = [
      SpecFixtures.mc_item("eval_1", "u_eval", answer: "B"),
      SpecFixtures.mc_item("eval_2", "u_eval", answer: "A"),
    ]
    backend = SpecFixtures.mock_backend([%({"answer": "B"}), %({"answer": "C"})])
    harness = Packsmith::Eval::Harness.new(backend)
    questions, keys = questions_and_keys(items)
    report = harness.run(questions, keys, report_stub)
    report.summary.total.should eq(2)
    report.summary.correct.should eq(1)
    report.summary.accuracy.should eq(0.5)
    report.by_type["mc"].total.should eq(2)
    report.human_summary.should contain("1/2 correct")
  end
end
