require "./spec_helper"

describe Packsmith::Splitter do
  it "assigns every unit to exactly one split, deterministically" do
    splitter = Packsmith::Splitter.new("salt-1")
    units = SpecFixtures.units
    first = units.map { |u| splitter.assign(u.id) }
    second = units.map { |u| splitter.assign(u.id) }
    first.should eq(second)
  end

  it "is a pure function of salt and unit id" do
    a = Packsmith::Splitter.new("salt-1").assign("u_0123456789abcdef")
    b = Packsmith::Splitter.new("salt-1").assign("u_0123456789abcdef")
    a.should eq(b)
  end

  it "reshuffles when the salt changes" do
    ids = (1..200).map { |i| "u_#{i.to_s.rjust(16, '0')}" }
    salt_a = Packsmith::Splitter.new("salt-a")
    salt_b = Packsmith::Splitter.new("salt-b")
    assignments_a = ids.map { |id| salt_a.assign(id) }
    assignments_b = ids.map { |id| salt_b.assign(id) }
    assignments_a.should_not eq(assignments_b)
  end

  it "approximates the configured ratios over many units" do
    splitter = Packsmith::Splitter.new("ratio-salt", 0.8, 0.1, 0.1)
    ids = (1..2000).map { |i| "u_#{i.to_s.rjust(16, '0')}" }
    tally = ids.map { |id| splitter.assign(id) }.tally
    (tally[Packsmith::Split::Train].to_f / ids.size).should be_close(0.8, 0.05)
    (tally[Packsmith::Split::Valid].to_f / ids.size).should be_close(0.1, 0.03)
    (tally[Packsmith::Split::Eval].to_f / ids.size).should be_close(0.1, 0.03)
  end

  it "rejects ratios that do not sum to 1" do
    expect_raises(Packsmith::ValidationError, /sum to 1.0/) do
      Packsmith::Splitter.new("salt", 0.8, 0.1, 0.2)
    end
  end

  it "buckets units into all three splits" do
    splitter = Packsmith::Splitter.new("salt")
    ids = (1..500).map { |i| "u_#{i.to_s.rjust(16, '0')}" }
    units = ids.map { |id| Packsmith::SourceUnit.new("p.md", "S #{id}", "text #{id} " * 10, "MIT") }
    buckets = splitter.split(units)
    buckets[Packsmith::Split::Train].should_not be_empty
    buckets[Packsmith::Split::Valid].should_not be_empty
    buckets[Packsmith::Split::Eval].should_not be_empty
    total = buckets.values.sum(&.size)
    total.should eq(units.size)
  end
end
