require "./spec_helper"

private def mock_structured_generator(scripted : Array(String)) : Packsmith::Generator::Structured
  bridge = Llamero::Native::MockBridge.new
  scripted.each { |response| bridge.scripted_responses << response }
  runtime = Llamero::Native::MLXRuntime.new(model_id: "mock-model", bridge: bridge)
  session = runtime.start_session
  session.load_model
  Packsmith::Generator::Structured.new("Widget Docs", session, "mock")
end

describe Packsmith::Generator::Structured do
  unit = SpecFixtures.units.find!(&.section.==("Widgets > Installing widgets"))

  it "accepts a schema-valid training draft and stamps provenance" do
    draft = {
      "instruction"   => "How do you install a widget?",
      "output"        => "Run widget install from the project root; the installer validates the manifest first.",
      "question_type" => "api_usage",
      "difficulty"    => "basic",
    }.to_json
    generator = mock_structured_generator([draft])
    items = generator.training_items(unit, 1)
    items.size.should eq(1)
    items.first.source_unit_ids.should eq([unit.id])
    items.first.question_type.should eq("api_usage")
  end

  it "rejects a training draft with an out-of-set question_type and logs it" do
    draft = {
      "instruction"   => "How do you install a widget?",
      "output"        => "Run widget install.",
      "question_type" => "interpretive_dance",
      "difficulty"    => "basic",
    }.to_json
    generator = mock_structured_generator([draft])
    items = generator.training_items(unit, 1)
    items.should be_empty
    generator.log.any?(&.includes?("question_type")).should be_true
  end

  it "rejects unparseable model output without crashing (logged, skipped)" do
    generator = mock_structured_generator(["this is not json"])
    items = generator.training_items(unit, 1)
    items.should be_empty
    generator.log.any?(&.includes?("structured parse failed")).should be_true
  end

  it "accepts an eval draft whose answer_quote appears in the source unit" do
    draft = {
      "question"     => "What does the installer validate before copying files?",
      "choices"      => ["The license header", "The widget manifest", "The Crystal version", "The store schema"],
      "answer"       => "B",
      "rationale"    => "Stated directly in the excerpt.",
      "answer_quote" => "The installer validates the widget manifest before copying any files into the project tree.",
    }.to_json
    generator = mock_structured_generator([draft])
    items = generator.eval_items(unit, 1)
    items.size.should eq(1)
    items.first.probe_type.should eq("mc")
    items.first.answer.should eq("B")
  end

  it "rejects an eval draft whose answer_quote is hallucinated" do
    draft = {
      "question"     => "What color is the installer?",
      "choices"      => ["Red", "Green", "Blue", "Mauve"],
      "answer"       => "D",
      "rationale"    => "Vibes.",
      "answer_quote" => "The installer is famously mauve.",
    }.to_json
    generator = mock_structured_generator([draft])
    items = generator.eval_items(unit, 1)
    items.should be_empty
    generator.log.any?(&.includes?("answer_quote not found")).should be_true
  end

  it "rejects an eval draft with a bad answer letter" do
    draft = {
      "question"     => "What does the installer validate?",
      "choices"      => ["a", "b", "c", "d"],
      "answer"       => "Q",
      "rationale"    => "",
      "answer_quote" => "The installer validates the widget manifest before copying any files into the project tree.",
    }.to_json
    generator = mock_structured_generator([draft])
    generator.eval_items(unit, 1).should be_empty
  end

  it "raises usage errors for malformed generator specs" do
    expect_raises(Packsmith::UsageError) do
      Packsmith::Generator::Structured.build("X", "carrier-pigeon:gpt-4")
    end
    expect_raises(Packsmith::UsageError) do
      Packsmith::Generator::Structured.build("X", "mlx:")
    end
  end
end
