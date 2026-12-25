# frozen_string_literal: true

require "spec_helper"
require_relative "../../support/ractor"

# The Context architecture (CONTEXT-ARCHITECTURE.md): every piece of module-
# and class-level state in this gem is one of exactly two things.
#
# GLOBAL READ-ONLY is built once while the gem loads, deep-frozen with
# Ractor.make_shareable and read by every Ractor. CONTEXT is per Ractor and
# lives in an Eikopixel::Png::Context slot.
#
# These examples pin that from both sides: a worker Ractor validates a file,
# the global tables are shareable, context state does not leak between Ractors,
# and no class in lib carries a lazily set class-level instance variable. The
# Ractor API prints an experimental warning, which is expected.
RSpec.describe "Eikopixel::Png context Ractor safety" do
  let(:valid_png) do
    File.expand_path("../../fixtures/pngsuite/basic/non_interlaced/basn0g01.png",
                     __dir__)
  end
  let(:corrupt_png) do
    File.expand_path("../../fixtures/pngsuite/corrupted/xhdn0g08.png", __dir__)
  end

  # Ruby < 3.4 raises Ractor::UnsafeError when a worker Ractor autoloads a
  # constant ("require by autoload on non-main Ractor is not supported"), so
  # every constant the worker blocks name is touched here first.
  # rubocop:disable-next RSpec/BeforeAfterAll -- the warm-up must run once, in the main Ractor, before any example spawns workers
  before(:all) do
    Eikopixel::Png.context
    Eikopixel::Png::Diagnostics::Catalog.default
    Eikopixel::Png::Services::ProfileManager.get_profile("web")
    Eikopixel::Png::Validators::ChunkRegistry.validator_for("IHDR")
    Eikopixel::Png::Services::ValidationService.analyze_file(
      File.expand_path("../../fixtures/pngsuite/basic/non_interlaced/basn0g01.png", __dir__),
    )
  end

  # A worker Ractor sees neither described_class nor example locals, so every
  # constant inside a block is spelled out.
  def analyze_in_worker(path, options = {})
    ractor_result(Ractor.new(path, options) do |file, opts|
      Eikopixel::Png::Services::ValidationService
        .new(Eikopixel::Png::Readers::FullLoadReader.new(file), file, opts).analyze
    end)
  end

  # Every field a finding carries, so two analyses can be compared without
  # rendering (a corrupted chunk type is not valid UTF-8 and cannot be).
  def finding_fields(analysis)
    analysis.diagnostics.map do |finding|
      [finding.severity, finding.requirement_id, finding.message,
       finding.chunk_type, finding.chunk_offset, finding.chunk_index,
       finding.field, finding.expected, finding.actual, finding.citation_uri,
       finding.citation_label, finding.profile]
    end
  end

  describe "validating inside a worker Ractor" do
    it "answers the conformance question for a conforming file" do
      analysis = analyze_in_worker(valid_png)

      expect(analysis).to be_a(Eikopixel::Png::Analysis)
      expect(analysis.valid?).to be(true)
      expect(analysis.file_type).to eq("PNG")
      expect(analysis.file_size).to eq(164)
      expect(analysis.chunk_types).to eq(%w[IHDR gAMA IDAT IEND])
    end

    it "carries every finding of a non-conforming file" do
      analysis = analyze_in_worker(corrupt_png)

      expect(analysis.valid?).to be(false)
      expect(analysis.errors.map(&:requirement_id)).to include("png.IHDR.crc")
      expect(analysis.errors.first.citation_label).to include("ISO/IEC 15948")
    end

    it "answers the same question as the main Ractor" do
      worker = analyze_in_worker(corrupt_png, profile: "web")
      main = Eikopixel::Png::Services::ValidationService
        .analyze_file(corrupt_png, profile: "web")

      expect(finding_fields(worker)).to eq(finding_fields(main))
      expect(worker.coverage.to_h).to eq(main.coverage.to_h)
    end

    it "applies the profile the caller selected" do
      analysis = analyze_in_worker(corrupt_png, profile: "print")

      expect(analysis.diagnostics.map(&:requirement_id))
        .to include("profile.file.required-missing")
    end

    it "publishes a frozen, shareable answer" do
      analysis = analyze_in_worker(valid_png)

      expect(analysis).to be_frozen
      expect(Ractor.shareable?(analysis)).to be(true)
      expect(analysis.diagnostics).to all(be_frozen)
    end

    it "refuses to build the Lutaml report model in a worker" do
      error = ractor_result(Ractor.new(valid_png) do |file|
        Eikopixel::Png::Services::ValidationService.validate_file(file)
        nil
      rescue Eikopixel::Png::Error => e
        e.message
      end)

      expect(error).to include("lutaml-model cannot construct a model")
      expect(error).to include("#analyze")
    end
  end

  describe Eikopixel::Png::Context do
    it "gives the calling Ractor one Context" do
      expect(Eikopixel::Png.context).to equal(Eikopixel::Png.context)
      expect(described_class.current).to equal(Eikopixel::Png.context)
    end

    it "gives a worker Ractor a Context of its own" do
      worker_id = ractor_result(Ractor.new { Eikopixel::Png.context.object_id })

      expect(worker_id).not_to eq(Eikopixel::Png.context.object_id)
    end

    it "keeps a slot in the Ractor that filled it" do
      Eikopixel::Png.context.store(:ractor_spec_probe, :main)

      probed = ractor_result(Ractor.new do
        Eikopixel::Png.context[:ractor_spec_probe]
      end)

      expect(probed).to be_nil
      expect(Eikopixel::Png.context[:ractor_spec_probe]).to eq(:main)
    ensure
      Eikopixel::Png.context.delete(:ractor_spec_probe)
    end

    it "builds a slot's value once per Ractor" do
      Eikopixel::Png.context.delete(:ractor_spec_probe)

      first = Eikopixel::Png.context.fetch(:ractor_spec_probe) { [].freeze }

      expect(Eikopixel::Png.context[:ractor_spec_probe]).to equal(first)
    ensure
      Eikopixel::Png.context.delete(:ractor_spec_probe)
    end

    it "builds an explicit context with its own configuration" do
      context = described_class.new

      expect(context.configuration).to be_a(Eikopixel::Png::Configuration)
      expect(context.configuration).not_to equal(Eikopixel::Png::Configuration.instance)
    end
  end

  describe "context state" do
    it "configures each Ractor separately" do
      main = Eikopixel::Png::Configuration.instance
      main.color_enabled = false

      worker_enabled = ractor_result(Ractor.new do
        Eikopixel::Png::Configuration.instance.color_enabled?
      end)

      expect(worker_enabled).to be(true)
      expect(Eikopixel::Png::Configuration.instance.color_enabled?).to be(false)
    ensure
      Eikopixel::Png::Configuration.reset!
    end

    it "resets only the calling Ractor's configuration" do
      Eikopixel::Png::Configuration.instance.color_enabled = false
      Eikopixel::Png::Configuration.reset!

      expect(Eikopixel::Png::Configuration.instance.color_enabled?).to be(true)
    end

    it "caches results per Ractor" do
      entry = Struct.new(:file_size, :validation_result,
                         keyword_init: true).new(file_size: 1, validation_result: nil)
      Eikopixel::Png::Services::ValidationCache.instance.store(valid_png, {}, entry)

      cached = ractor_result(Ractor.new(valid_png) do |file|
        Eikopixel::Png::Services::ValidationCache.instance.cached?(file)
      end)

      expect(cached).to be(false)
      expect(Eikopixel::Png::Services::ValidationCache.instance.cached?(valid_png))
        .to be(true)
    ensure
      Eikopixel::Png::Services::ValidationCache.reset!
    end

    it "hands each Ractor its own profile manager" do
      worker_id = ractor_result(Ractor.new do
        Eikopixel::Png::Container.profile_manager.object_id
      end)

      expect(worker_id).not_to eq(Eikopixel::Png::Container.profile_manager.object_id)
    end
  end

  describe "global read-only state" do
    it "shares one catalog with every Ractor" do
      expect(Ractor.shareable?(Eikopixel::Png::Diagnostics::Catalog::DEFAULT))
        .to be(true)
      expect(Eikopixel::Png::Diagnostics::Catalog.default)
        .to equal(Eikopixel::Png::Diagnostics::Catalog::DEFAULT)
    end

    it "shares the profile table with every Ractor" do
      expect(Ractor.shareable?(Eikopixel::Png::Services::ProfileManager::PROFILES))
        .to be(true)
      expect(Eikopixel::Png::Services::ProfileManager.get_profile("web")).to be_frozen
    end

    it "shares the validator table with every Ractor" do
      expect(Ractor.shareable?(Eikopixel::Png::Validators::ChunkRegistry::VALIDATORS))
        .to be(true)
      expect(Eikopixel::Png::Validators::ChunkRegistry.validator_for("IHDR"))
        .to equal(Eikopixel::Png::Validators::Critical::IhdrValidator)
    end

    it "reads the same tables from a worker Ractor" do
      tables = ractor_result(Ractor.new do
        [
          Eikopixel::Png::Diagnostics::Catalog.default.fetch("png.IHDR.missing").severity,
          Eikopixel::Png::Services::ProfileManager.available_profiles,
          Eikopixel::Png::Validators::ChunkRegistry.validator_for("acTL").to_s,
        ]
      end)

      expect(tables).to eq([
                             "error",
                             %i[archive default minimal print strict web],
                             "Eikopixel::Png::Validators::Apng::ActlValidator",
                           ])
    end
  end

  describe "the main-Ractor predicate" do
    it "answers true in the main Ractor and false in a worker" do
      expect(Eikopixel::Png.main_ractor?).to be(true)
      expect(ractor_result(Ractor.new { Eikopixel::Png.main_ractor? })).to be(false)
    end

    it "keeps the Ruby 3.4-only spelling out of the library" do
      # 0.2.2 asked Ractor.main? and every validate on Ruby 3.0-3.3 raised
      # NoMethodError; the gem supports those Rubies, so no library file may
      # call it (comments excluded).
      lib = File.expand_path("../../lib", __dir__)
      offenders = Dir.glob(File.join(lib, "**/*.rb")).select do |path|
        File.foreach(path).any? { |line| !line.strip.start_with?("#") && line.include?("Ractor.main?") }
      end

      expect(offenders).to be_empty
    end
  end

  describe "class-level state" do
    # The gem's own modules and classes carry no class-level instance
    # variables: a worker Ractor that writes one raises Ractor::IsolationError,
    # and one that reads an unshareable one raises too.
    #
    # The classes that subclass a third-party base are not the gem's own state:
    # Models::* is lutaml-model's declarative class state, BinData::* is
    # BinData's, and Cli is Thor's. Those are why the read path uses
    # Readers::ChunkRecord, why the validators deal in Diagnostics::Finding, and
    # why Models::FileAnalysis is built by the main Ractor only.
    def third_party_bases
      [Lutaml::Model::Serializable, BinData::Base, Thor::Base]
    end

    def own_modules
      ObjectSpace.each_object(Module).filter_map do |mod|
        next unless mod.name.to_s.start_with?("Eikopixel::Png")
        next if third_party_bases.any? { |base| mod.is_a?(Class) && mod < base }

        mod
      end
    end

    it "keeps every class-level value global read-only" do
      Eikopixel::Png::Services::ValidationService.analyze_file(valid_png)
      Eikopixel::Png::Services::ValidationService.validate_file(valid_png)
      Eikopixel::Png.context.profile_manager
      Eikopixel::Png::Model.view_class_for("IHDR")

      owners = own_modules.flat_map { |mod| [mod, mod.singleton_class] }
      # ObjectSpace stops reporting plain objects once a Ractor exists, so pin
      # that the module walk still sees the gem before trusting the verdict.
      expect(own_modules.size).to be > 50
      # A class-level value may only be declarative, frozen content. Anything
      # else is state a worker Ractor cannot read (or would write).
      unshareable = owners.flat_map do |owner|
        owner.instance_variables.filter_map do |name|
          "#{owner}#{name}" unless Ractor.shareable?(owner.instance_variable_get(name))
        end
      end

      expect(unshareable).to be_empty
    end
  end
end
