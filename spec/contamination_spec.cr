require "./spec_helper"

private def assignments_for(train_unit : String, eval_unit : String) : Hash(String, Packsmith::Split)
  {
    train_unit => Packsmith::Split::Train,
    eval_unit  => Packsmith::Split::Eval,
  }
end

describe Packsmith::ContaminationGuard do
  guard = Packsmith::ContaminationGuard.new

  it "passes a clean split" do
    train = [SpecFixtures.train_item("u_train")]
    evals = [SpecFixtures.mc_item("eval_1", "u_eval")]
    guard.check(train, evals, assignments_for("u_train", "u_eval")).should be_empty
  end

  it "fails closed when a training item cites an eval unit" do
    train = [SpecFixtures.train_item("u_eval")]
    evals = [SpecFixtures.mc_item("eval_1", "u_eval")]
    violations = guard.check(train, evals, assignments_for("u_train", "u_eval"))
    violations.any?(&.includes?("cites EVAL source unit")).should be_true
    expect_raises(Packsmith::ContaminationError) do
      guard.check!(train, evals, assignments_for("u_train", "u_eval"))
    end
  end

  it "fails when an eval item cites a train unit" do
    train = [SpecFixtures.train_item("u_train")]
    evals = [SpecFixtures.mc_item("eval_1", "u_train")]
    violations = guard.check(train, evals, assignments_for("u_train", "u_eval"))
    violations.any?(&.includes?("cites TRAIN source unit")).should be_true
  end

  it "fails on unknown unit ids (nothing escapes the index)" do
    train = [SpecFixtures.train_item("u_ghost")]
    evals = [SpecFixtures.mc_item("eval_1", "u_eval")]
    violations = guard.check(train, evals, assignments_for("u_train", "u_eval"))
    violations.any?(&.includes?("unknown source unit")).should be_true
  end

  it "detects duplicate questions across train and eval" do
    evals = [SpecFixtures.mc_item("eval_1", "u_eval")]
    train = [SpecFixtures.train_item("u_train", instruction: evals.first.question)]
    violations = guard.check(train, evals, assignments_for("u_train", "u_eval"))
    violations.any?(&.includes?("duplicates train")).should be_true
  end

  it "detects eval answer text verbatim inside a training output" do
    evals = [SpecFixtures.mc_item("eval_1", "u_eval")]
    train = [SpecFixtures.train_item("u_train", output: "Remember: " + evals.first.answer_quote)]
    violations = guard.check(train, evals, assignments_for("u_train", "u_eval"))
    violations.any?(&.includes?("verbatim")).should be_true
  end

  it "detects high n-gram overlap between train and eval items" do
    shared = "the installer validates the widget manifest before copying any files into the project tree"
    evals = [Packsmith::EvalItem.new(
      id: "eval_1",
      question: "What happens first?",
      answer: "B",
      source_unit_ids: ["u_eval"],
      probe_type: "mc",
      choices: %w[a b c d],
      answer_quote: shared,
    )]
    train = [SpecFixtures.train_item("u_train", instruction: "Recall the rule.", output: shared)]
    violations = guard.check(train, evals, assignments_for("u_train", "u_eval"))
    violations.any?(&.includes?("Jaccard")).should be_true
  end

  it "reports every violation, not just the first" do
    evals = [SpecFixtures.mc_item("eval_1", "u_train")]
    train = [SpecFixtures.train_item("u_eval", instruction: evals.first.question)]
    violations = guard.check(train, evals, assignments_for("u_train", "u_eval"))
    violations.size.should be >= 2
  end
end
