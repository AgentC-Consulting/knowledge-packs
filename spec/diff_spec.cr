require "./spec_helper"

private def report_json(correct : Int32, total : Int32, invalid : Int32 = 0,
                        adapter : String? = nil, eval_hash : String = "cafe") : String
  report = Packsmith::Eval::Report.new(
    pack_id: "spec.pack", pack_version: "0.1.0", model: "test-model",
    adapter: adapter, runtime: "mock", temperature: 0.0,
    eval_hash: eval_hash, started_at: Time.utc.to_rfc3339)
  total.times do |i|
    report.record(Packsmith::Eval::Report::ItemResult.new(
      id: "eval_#{i}", probe_type: "mc", expected: "A",
      observed: i < correct ? "A" : "B",
      correct: i < correct, invalid: i < invalid, retries: 0))
  end
  report.finalize!.to_json
end

describe Packsmith::Diff do
  it "computes the accuracy delta between base and adapter reports" do
    base = Packsmith::Eval::Report.from_json(report_json(4, 10))
    adapter = Packsmith::Eval::Report.from_json(report_json(7, 10, adapter: "adapters/x"))
    diff = Packsmith::Diff.new("base.json", base, "adapter.json", adapter)
    diff.delta_accuracy.should eq(0.3)
    diff.delta_correct.should eq(3)
    diff.passed.should be_true
  end

  it "passes the CI gate when the delta clears the threshold" do
    base = Packsmith::Eval::Report.from_json(report_json(4, 10))
    adapter = Packsmith::Eval::Report.from_json(report_json(7, 10))
    diff = Packsmith::Diff.new("b", base, "a", adapter, 0.10)
    diff.passed.should be_true
  end

  it "fails the CI gate when the adapter learned nothing" do
    base = Packsmith::Eval::Report.from_json(report_json(4, 10))
    adapter = Packsmith::Eval::Report.from_json(report_json(4, 10))
    diff = Packsmith::Diff.new("b", base, "a", adapter, 0.10)
    diff.passed.should be_false
    diff.human_summary.should contain("FAIL")
  end

  it "handles regressions with a negative delta" do
    base = Packsmith::Eval::Report.from_json(report_json(6, 10))
    adapter = Packsmith::Eval::Report.from_json(report_json(3, 10))
    diff = Packsmith::Diff.new("b", base, "a", adapter, 0.0)
    diff.delta_accuracy.should eq(-0.3)
    diff.passed.should be_false
  end

  it "refuses to compare reports from different eval sets" do
    base = Packsmith::Eval::Report.from_json(report_json(4, 10, eval_hash: "aaaa"))
    adapter = Packsmith::Eval::Report.from_json(report_json(7, 10, eval_hash: "bbbb"))
    expect_raises(Packsmith::ValidationError, /eval_hash mismatch/) do
      Packsmith::Diff.new("b", base, "a", adapter)
    end
  end
end

describe Packsmith::Manifest do
  it "round-trips through JSON and validates" do
    manifest = Packsmith::Manifest.from_json(
      File.read(File.join(__DIR__, "..", "packs", "llamero-docs", "pack.manifest.json")))
    manifest.validate!
    manifest.pack.id.should eq("agentc.llamero-docs")
    reparsed = Packsmith::Manifest.from_json(manifest.to_pretty_json)
    reparsed.splits.salt.should eq(manifest.splits.salt)
  end

  it "detects file drift via verify_files" do
    dir = File.tempname("kp_spec")
    Dir.mkdir_p(dir)
    File.write(File.join(dir, "data.jsonl"), %({"a":1}) + "\n")
    manifest = Packsmith::Manifest.from_json(
      File.read(File.join(__DIR__, "..", "packs", "llamero-docs", "pack.manifest.json")))
    manifest.update_files!(dir, ["data.jsonl"])
    manifest.verify_files(dir).should be_empty
    File.write(File.join(dir, "data.jsonl"), %({"a":2}) + "\n")
    mismatches = manifest.verify_files(dir)
    mismatches.should_not be_empty
    mismatches.first.should contain("sha256 drifted")
  ensure
    FileUtils.rm_rf(dir) if dir
  end

  it "counts JSONL records in the file table" do
    dir = File.tempname("kp_spec_records")
    Dir.mkdir_p(dir)
    File.write(File.join(dir, "data.jsonl"), %({"a":1}\n{"a":2}\n))
    manifest = Packsmith::Manifest.from_json(
      File.read(File.join(__DIR__, "..", "packs", "llamero-docs", "pack.manifest.json")))
    manifest.update_files!(dir, ["data.jsonl"])
    manifest.files.first.records.should eq(2)
  ensure
    FileUtils.rm_rf(dir) if dir
  end
end
