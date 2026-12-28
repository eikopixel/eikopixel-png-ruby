# frozen_string_literal: true

require_relative "../../script/coverage_matrix"

RSpec.describe "Chunk coverage matrix" do
  subject(:generator) { Eikopixel::Png::CoverageMatrix.new }

  let(:matrix) { generator.build }
  let(:rows) { matrix.fetch("chunks") }

  it "keeps both committed artifacts current" do
    generator.render(matrix).each do |name, content|
      path = File.join(Eikopixel::Png::CoverageMatrix::ROOT, "docs/coverage", name)
      expect(File.read(path)).to eq(content),
                                 "#{name} is stale; run bundle exec rake coverage:matrix"
    end
  end

  it "counts fixture chunks once across profiles, including unregistered chunks" do
    measured = matrix.fetch("measured").to_h do |row|
      [[row.fetch("subformat"), row.fetch("chunk")], row]
    end
    expect(measured.keys).to eq(measured.keys.sort)
    expect(measured.fetch(%w[APNG acTL])).to include("seen" => 1, "checked" => 1)
    expect(measured.fetch(%w[APNG fcTL])).to include("seen" => 2, "checked" => 2)
    expect(measured.fetch(%w[APNG fdAT])).to include("seen" => 1, "checked" => 1)
    expect(measured.fetch(%w[PNG iDOT])).to include("seen" => 2, "checked" => 2)
    expect(measured.fetch(%w[PNG eXIf])).to include("seen" => 5, "checked" => 0)
    expect(measured.fetch(%w[MNG IHDR])).to include("seen" => 2, "checked" => 2)
    expect(measured.fetch(%w[JNG JHDR])).to include("seen" => 6, "checked" => 6,
                                                    "requirement_count" => 2)
    expect(measured.fetch(%w[UNKNOWN IHDR])).to include("seen" => 6)
  end

  it "groups the entire animation under APNG, including shared PNG chunks" do
    animation = Eikopixel::Png::CoverageMatrix.new(fixtures: ["spec/fixtures/apng/two-frame.apng"])
    rows = animation.build.fetch("measured")
    expect(rows.map { |row| row.fetch("subformat") }.uniq).to eq(["APNG"])
    expect(rows.map { |row| row.fetch("chunk") }).to include("IHDR", "IDAT", "IEND")
  end

  it "counts every profile finding and subtracts distinct fired requirements" do
    expect(matrix.fetch("profile_diagnostics")).to eq(
      "archive" => 217, "default" => 27, "minimal" => 27,
      "print" => 212, "strict" => 27, "web" => 80
    )
    missing = matrix.fetch("unfired_ids")
    expect(missing).to eq(missing.uniq.sort)
    expect(missing).to include("jng.JHDR.width-zero")
    expect(missing & %w[jng.JHDR.color-type all.signature.unknown
                        profile.file.required-missing profile.file.prohibited-present]).to be_empty
  end

  it "changes both artifacts when only measured coverage changes" do
    original = generator.render(matrix)
    matrix.fetch("measured").first["seen"] += 1
    generator.render(matrix).each { |name, content| expect(content).not_to eq(original.fetch(name)) }
  end

  it "includes all registered validators and available profiles" do
    expect(rows.size).to eq(47)
    expect(rows.map { |row| row.fetch("chunk") }).to eq(
      Eikopixel::Png::Validators::ChunkRegistry::VALIDATOR_PATHS.keys.sort,
    )
    expect(matrix.fetch("profiles")).to eq(
      Eikopixel::Png::Services::ProfileManager.available_profiles.map(&:to_s).sort,
    )
    expect(rows.count { |row| (row.fetch("subformats") & %w[PNG APNG]).any? }).to eq(28)
    expect(rows.count { |row| (row.fetch("subformats") & %w[MNG JNG]).any? }).to eq(19)
  end

  it "reports the four profile statuses" do
    web = rows.to_h { |row| [row.fetch("chunk"), row.fetch("profiles").fetch("web")] }
    expect(web.slice("IHDR", "tEXt", "iCCP", "acTL")).to eq(
      "IHDR" => "required", "tEXt" => "optional",
      "iCCP" => "prohibited", "acTL" => "undefined"
    )
  end

  it "changes both artifacts when profile policy changes" do
    manager = Eikopixel::Png::Services::ProfileManager
    profile = manager.get_profile(:web).merge(required_chunks: %w[IHDR IDAT IEND acTL])
    original = generator.render
    allow(manager).to receive(:get_profile).and_call_original
    allow(manager).to receive(:get_profile).with(:web).and_return(profile)
    generator.render.each { |name, content| expect(content).not_to eq(original.fetch(name)) }
  end

  it "changes both artifacts when a registry entry changes" do
    registry = Eikopixel::Png::Validators::ChunkRegistry
    original = generator.render
    stub_const("Eikopixel::Png::Validators::ChunkRegistry::VALIDATOR_PATHS",
               registry::VALIDATOR_PATHS.except("iDOT"))
    generator.render.each { |name, content| expect(content).not_to eq(original.fetch(name)) }
  end

  it "counts requirement IDs once regardless of emitter site count" do
    emitter = Eikopixel::Png::Diagnostics::Catalog::Emitter.new(
      file: "validators/critical/ihdr_validator.rb", call: "validate", sites: 3,
    )
    requirement = Eikopixel::Png::Diagnostics::Catalog::Requirement.new(
      id: "png.IHDR.test", emitters: [emitter, emitter],
    )
    inventory = instance_double(Eikopixel::Png::Diagnostics::Catalog, requirements: [requirement])
    allow(Eikopixel::Png::Diagnostics::Catalog).to receive(:default).and_return(inventory)
    inventory_rows = Eikopixel::Png::CoverageMatrix.new(fixtures: []).build.fetch("chunks")
    ihdr = inventory_rows.find { |row| row.fetch("chunk") == "IHDR" }
    expect(ihdr.fetch("requirement_count")).to eq(1)
  end

  it "honors wildcard optional policy after required and prohibited entries" do
    manager = Eikopixel::Png::Services::ProfileManager
    profile = manager.get_profile(:web).merge(optional_chunks: ["*"])
    allow(manager).to receive(:get_profile).and_call_original
    allow(manager).to receive(:get_profile).with(:web).and_return(profile)
    web = rows.to_h { |row| [row.fetch("chunk"), row.fetch("profiles").fetch("web")] }
    expect(web.slice("IHDR", "iCCP", "acTL")).to eq(
      "IHDR" => "required", "iCCP" => "prohibited", "acTL" => "optional",
    )
  end
end
