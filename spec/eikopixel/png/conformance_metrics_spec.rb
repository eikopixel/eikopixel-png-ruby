# frozen_string_literal: true

require "spec_helper"
require_relative "../../../script/conformance_metrics"

RSpec.describe ConformanceMetrics do
  let(:committed_path) do
    File.expand_path("../../../data/conformance_metrics.json", __dir__)
  end
  let(:committed) { JSON.parse(File.read(committed_path)) }
  let(:measured) { JSON.parse(described_class.json) }

  it "matches the committed measurement byte for byte when regenerated" do
    expect(described_class.json).to eq(File.read(committed_path)),
                                    "data/conformance_metrics.json is stale; " \
                                    "run `rake conformance:metrics`"
  end

  it "measures every shipped profile once, ordered by name" do
    names = measured.fetch("profiles").map { |row| row.fetch("profile") }
    expected = Eikopixel::Png::Services::ProfileManager.available_profiles
      .map(&:to_s).sort
    expect(names).to eq(expected)
  end

  it "states a definition for every measure it publishes" do
    expect(measured.fetch("definitions").keys).to match_array(
      %w[fixture_pass_percent optional_chunks prohibited_chunks
         registered_percent required_chunks rules],
    )
    expect(measured.fetch("definitions").values)
      .to all(be_a(String).and(satisfy { |s| s.end_with?(".") }))
  end

  it "derives every percentage from its published counts" do
    measured.fetch("profiles").each do |row|
      expect(row.fetch("rules")).to be_positive
      expect(row.fetch("registered")).to be <= row.fetch("rules")
      expected = (100.0 * row.fetch("registered") / row.fetch("rules")).round(1)
      expect(row.fetch("registered_percent")).to eq(expected)

      fixtures = row.fetch("fixtures")
      expected_fixtures = (100.0 * fixtures.fetch("passed") / fixtures.fetch("total")).round(1)
      expect(fixtures.fetch("percent")).to eq(expected_fixtures)
      expect(fixtures.fetch("passed")).to be <= fixtures.fetch("total")
    end
  end

  it "counts the catalog requirements and the shipped fixture corpus" do
    catalog = Eikopixel::Png::Diagnostics::Catalog.default
    row = measured.fetch("profiles").first
    expect(row.fetch("rules")).to eq(catalog.requirements.size)
    expect(row.fetch("fixtures").fetch("total")).to eq(described_class.fixture_files.size)
    expect(row.fetch("specification")).to eq(catalog.specifications.fetch("iso15948").url)
  end

  it "counts each profile's chunk policy as the profile manager declares it" do
    measured.fetch("profiles").each do |row|
      profile = Eikopixel::Png::Services::ProfileManager.get_profile(row.fetch("profile"))
      expect(row.fetch("required_chunks")).to eq(Array(profile[:required_chunks]).size)
      expect(row.fetch("prohibited_chunks")).to eq(Array(profile[:prohibited_chunks]).size)
      expect(row.fetch("optional_chunks")).to eq(described_class.optional_chunks(profile).size)
    end
  end

  it "publishes the data file as the script builds it" do
    expect(measured).to eq(committed)
  end
end
