#!/usr/bin/env ruby
# frozen_string_literal: true

# Measures the shipped PNG validation profiles from the library itself.
#
# Output is deterministic JSON (no timestamps, sorted keys). The committed
# data/conformance_metrics.json is this script's output; the spec suite fails
# when the committed file and a fresh measurement differ.
#
# Measures, per shipped profile (archive, default, minimal, print, strict,
# web):
#
#   rules             Conformance requirements of the diagnostic catalog
#                     (config/diagnostics.yml, informational findings
#                     excluded); every profile runs the full catalog.
#   registered        Requirements whose emitters are all call sites in
#                     shipped source files under lib/eikopixel/png.
#   fixtures          Shipped fixture corpus (spec/fixtures, one committed
#                     golden report per fixture under
#                     spec/fixtures/diagnostics): a fixture passes under the
#                     profile when its non-profile diagnostics equal the
#                     committed golden report and its profile.* diagnostics
#                     equal the policy findings the profile's chunk lists
#                     imply for the fixture's chunk types.
#   required_chunks /
#   optional_chunks /
#   prohibited_chunks Chunk types the profile's chunk policy names.

require "json"
require_relative "../lib/eikopixel/png"

module ConformanceMetrics
  ROOT = File.expand_path("..", __dir__).freeze
  SCHEMA = 1
  SOURCE = "https://github.com/eikopixel/eikopixel-png-ruby"
  FIXTURES = File.join(ROOT, "spec/fixtures").freeze
  GOLDENS = File.join(FIXTURES, "diagnostics").freeze
  LIB = File.join(ROOT, "lib/eikopixel/png").freeze
  REQUIREMENT_PREFIX = "profile."

  DEFINITIONS = {
    "rules" => "Declared requirement rules of the lens: the conformance requirements of the diagnostic catalog (config/diagnostics.yml; informational findings excluded), which every profile runs.",
    "registered_percent" => "Percentage of the profile's declared requirement rules whose emitters are all call sites in shipped source files under lib/eikopixel/png.",
    "fixture_pass_percent" => "Percentage of the shipped fixture corpus (spec/fixtures, one committed golden report per fixture under spec/fixtures/diagnostics) that passes under the profile: the non-profile diagnostics equal the golden report, and the profile.* diagnostics equal the policy findings the profile's chunk lists imply for the fixture's chunk types (a required chunk absent, a prohibited chunk present).",
    "required_chunks" => "Chunk types the profile requires to be present.",
    "optional_chunks" => "Chunk types the profile lists as optional (every registered chunk type when the profile allows any).",
    "prohibited_chunks" => "Chunk types the profile prohibits.",
  }.freeze

  module_function

  def build
    {
      "schema" => SCHEMA,
      "source" => SOURCE,
      "generated_by" => "script/conformance_metrics.rb",
      "definitions" => DEFINITIONS,
      "profiles" => profiles.map { |name| measure(name) },
    }
  end

  def profiles
    Eikopixel::Png::Services::ProfileManager.available_profiles.sort
  end

  def measure(name)
    profile = Eikopixel::Png::Services::ProfileManager.get_profile(name)
    requirements = Eikopixel::Png::Diagnostics::Catalog.default.requirements
    registered = requirements.count { |requirement| shipped_emitters?(requirement) }
    {
      "profile" => name.to_s,
      "description" => "#{profile[:name]}: #{profile[:description]}",
      "specification" => specification,
      "rules" => requirements.size,
      "registered" => registered,
      "registered_percent" => percent(registered, requirements.size),
      "fixtures" => fixture_measure(name, profile),
      "required_chunks" => Array(profile[:required_chunks]).size,
      "optional_chunks" => optional_chunks(profile).size,
      "prohibited_chunks" => Array(profile[:prohibited_chunks]).size,
    }
  end

  def specification
    Eikopixel::Png::Diagnostics::Catalog.default.specifications
      .fetch("iso15948").url
  end

  def shipped_emitters?(requirement)
    requirement.emitters.any? &&
      requirement.emitters.all? { |emitter| File.file?(File.join(LIB, emitter.file)) }
  end

  def optional_chunks(profile)
    chunks = Array(profile[:optional_chunks])
    return Eikopixel::Png::Validators::ChunkRegistry.chunk_types if chunks == ["*"]

    chunks
  end

  def fixture_files
    @fixture_files ||= Dir.glob(File.join(FIXTURES, "**/*.{png,mng,jng}"))
      .reject { |path| path.start_with?("#{GOLDENS}/") }
      .sort
  end

  def golden_reports
    @golden_reports ||= fixture_files.to_h do |path|
      relative = path.delete_prefix("#{FIXTURES}/")
      golden = File.join(GOLDENS, "#{relative}.json")
      [path, JSON.parse(File.read(golden))]
    end
  end

  def fixture_measure(name, profile)
    passed = fixture_files.count { |path| fixture_passes?(path, name, profile) }
    total = fixture_files.size
    { "total" => total, "passed" => passed, "percent" => percent(passed, total) }
  end

  def fixture_passes?(path, name, profile)
    analysis = Eikopixel::Png::Services::ValidationService.validate_file(
      path, profile: name
    )
    report = analysis.validation_result
      .to_lens_report(filename: path).to_h
    diagnostics = report.fetch("diagnostics")
    golden = golden_reports.fetch(path).fetch("diagnostics")
    other = diagnostics.reject { |row| profile_diagnostic?(row) }
    applied = diagnostics.select { |row| profile_diagnostic?(row) }
      .map { |row| policy_key(row) }
    chunks = analysis.chunks.map(&:type)
    other == golden && applied == expected_policy(profile, chunks)
  rescue StandardError
    false
  end

  def profile_diagnostic?(diagnostic)
    diagnostic.fetch("requirement_id").start_with?(REQUIREMENT_PREFIX)
  end

  def policy_key(diagnostic)
    [diagnostic.fetch("requirement_id"),
     diagnostic.dig("context", "chunk_type")]
  end

  def expected_policy(profile, chunks)
    missing = Array(profile[:required_chunks]).reject { |type| chunks.include?(type) }
      .map { |type| ["profile.file.required-missing", type] }
    present = Array(profile[:prohibited_chunks]).select { |type| chunks.include?(type) }
      .map { |type| ["profile.file.prohibited-present", type] }
    missing + present
  end

  def percent(part, whole)
    return 0.0 if whole.zero?

    (100.0 * part / whole).round(1)
  end

  def canonical(value)
    case value
    when Hash then value.keys.sort.to_h { |key| [key, canonical(value[key])] }
    when Array then value.map { |item| canonical(item) }
    else value
    end
  end

  def json
    @json ||= "#{JSON.pretty_generate(canonical(build))}\n"
  end
end

if $PROGRAM_NAME == __FILE__
  File.write(ARGV.fetch(0), ConformanceMetrics.json) if ARGV[0]
  puts ConformanceMetrics.json unless ARGV[0]
end
