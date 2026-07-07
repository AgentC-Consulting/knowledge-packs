require "./spec_helper"

describe Packsmith::Chunker do
  it "splits markdown into heading-scoped units with heading trails" do
    units = SpecFixtures.units
    sections = units.map(&.section)
    sections.should contain("Widgets")
    sections.should contain("Widgets > Installing widgets")
    sections.should contain("Widgets > Widget lifecycle")
    sections.should contain("Gadgets > Gadget configuration")
  end

  it "resets the heading trail when a new top-level heading starts" do
    units = SpecFixtures.units
    gadget_config = units.find! { |u| u.section == "Gadgets > Gadget configuration" }
    gadget_config.section.should_not contain("Widgets")
  end

  it "keeps fenced code blocks inside their unit" do
    units = SpecFixtures.units
    widgets = units.find! { |u| u.section == "Widgets" }
    widgets.code_blocks.size.should eq(1)
    widgets.code_blocks.first.should contain("class ButtonWidget < Widget")
  end

  it "gives every unit a stable content-derived id" do
    first = SpecFixtures.units
    second = SpecFixtures.units
    first.map(&.id).should eq(second.map(&.id))
    first.each { |u| u.id.should match(/\Au_[0-9a-f]{16}\z/) }
  end

  it "changes the id when the content changes" do
    original = SpecFixtures.units.first
    changed = Packsmith::Chunker.new.chunk(
      SpecFixtures::SAMPLE_MARKDOWN.sub("reusable interface component", "disposable component"),
      "sources/curated/widgets.md", "MIT").first
    changed.id.should_not eq(original.id)
  end

  it "merges tiny sections into the previous unit instead of emitting stubs" do
    markdown = <<-MD
      # Big section

      This section has plenty of content so that it easily clears the minimum size threshold for
      becoming its own standalone source unit in the chunker.

      ## Stub

      Tiny.
      MD
    units = Packsmith::Chunker.new.chunk(markdown, "doc.md", "MIT")
    units.size.should eq(1)
    units.first.text.should contain("Tiny.")
  end

  it "extracts prose without code fences and naive sentences" do
    widgets = SpecFixtures.units.find! { |u| u.section == "Widgets" }
    widgets.prose.should_not contain("<button>")
    widgets.sentences.first.should start_with("A widget is a reusable interface component")
  end

  it "extracts inline code spans in order without duplicates" do
    widgets = SpecFixtures.units.find! { |u| u.section == "Widgets" }
    widgets.inline_code_spans.should eq(["config/widgets.cr", "render"])
  end
end
