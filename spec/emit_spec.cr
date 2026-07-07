require "./spec_helper"
require "file_utils"

describe Packsmith::Emit do
  item = Packsmith::TrainingItem.new(
    instruction: "What installs a widget?",
    output: "The widget install command.",
    source_unit_ids: ["u_1"],
    question_type: "api_usage",
    difficulty: "basic",
  )

  it "renders ChatML with the exact special-token framing" do
    text = Packsmith::Emit.chatml(item)
    text.should start_with("<|im_start|>system\n")
    text.should contain("<|im_start|>user\nWhat installs a widget?<|im_end|>\n")
    text.should end_with("<|im_start|>assistant\nThe widget install command.<|im_end|>")
  end

  it "writes canonical + mlx + alpaca + sharegpt views with identical record counts" do
    dir = File.tempname("kp_emit")
    Dir.mkdir_p(dir)
    begin
      Packsmith::Emit.write_training(dir, "train", [item, item])

      canonical = File.read_lines(File.join(dir, "train.jsonl"))
      canonical.size.should eq(2)
      Packsmith::TrainingItem.from_json(canonical.first).instruction.should eq(item.instruction)

      mlx = JSON.parse(File.read_lines(File.join(dir, "formats", "mlx", "train.jsonl")).first)
      mlx["text"].as_s.should contain("<|im_start|>assistant")

      alpaca = JSON.parse(File.read_lines(File.join(dir, "formats", "alpaca", "train.jsonl")).first)
      alpaca["instruction"].as_s.should eq(item.instruction)
      alpaca["output"].as_s.should eq(item.output)
      alpaca["input"].as_s.should eq("")

      sharegpt = JSON.parse(File.read_lines(File.join(dir, "formats", "sharegpt", "train.jsonl")).first)
      conversations = sharegpt["conversations"].as_a
      conversations.size.should eq(2)
      conversations[0]["from"].as_s.should eq("human")
      conversations[1]["from"].as_s.should eq("gpt")
      conversations[1]["value"].as_s.should eq(item.output)
    ensure
      FileUtils.rm_rf(dir)
    end
  end

  it "writes eval questions without answers and keys with them" do
    dir = File.tempname("kp_emit_eval")
    Dir.mkdir_p(dir)
    begin
      Packsmith::Emit.write_eval(dir, [SpecFixtures.mc_item("eval_1", "u_eval")])
      question = JSON.parse(File.read_lines(File.join(dir, "questions.jsonl")).first)
      question.as_h.has_key?("answer").should be_false
      key = JSON.parse(File.read_lines(File.join(dir, "answer_key.jsonl")).first)
      key["answer"].as_s.should eq("B")
    ensure
      FileUtils.rm_rf(dir)
    end
  end
end

describe Packsmith::Normalize do
  it "normalizes text for hashing and duplicate detection" do
    Packsmith::Normalize.text("The  `render`   MACRO ").should eq("the render macro")
  end

  it "normalizes answers forgivingly but keeps identifier punctuation" do
    Packsmith::Normalize.answer("  Amber::Server.configure.  ").should eq("amber::server.configure")
  end

  it "computes word n-grams and Jaccard similarity" do
    a = Packsmith::Normalize.ngrams("one two three four five six", 5)
    b = Packsmith::Normalize.ngrams("one two three four five seven", 5)
    a.size.should eq(2)
    Packsmith::Normalize.jaccard(a, a).should eq(1.0)
    Packsmith::Normalize.jaccard(a, b).should be < 1.0
  end
end
