# frozen_string_literal: true

require "spec_helper"
require "eikopixel/png/analyzers/metrics_analyzer"
require "eikopixel/png/commands/check_command"
require "eikopixel/png/reporters/yaml_reporter"

RSpec.describe "YAML output through YamlIO" do
  let(:result) do
    Eikopixel::Png::Models::ValidationResult.new(
      filename: "test.png", file_type: "PNG", file_size: 0,
    )
  end
  let(:analyzer) { Eikopixel::Png::Analyzers::MetricsAnalyzer.new(result) }
  let(:long_value) { "#{'long value ' * 30}test.png" }
  let(:metrics) { analyzer.analyze.merge("description" => long_value) }
  let(:analysis) do
    Eikopixel::Png::Models::FileAnalysis.new(
      file_path: long_value, file_type: "PNG", file_size: 0,
      validation_result: result, metrics: metrics
    )
  end

  before do
    allow(Eikopixel::Png::YamlIO).to receive(:dump).and_call_original
  end

  it "serializes analyzer metrics without using Hash#to_yaml" do
    allow(analyzer).to receive(:analyze).and_return(metrics)
    allow(metrics).to receive(:to_yaml).and_raise("must use YamlIO.dump")

    expect(YAML.safe_load(analyzer.to_yaml, permitted_classes: [Symbol]))
      .to eq(metrics)
    expect(Eikopixel::Png::YamlIO).to have_received(:dump).with(metrics)
  end

  it "serializes reports through the wrapper" do
    output = StringIO.new

    Eikopixel::Png::Reporters::YamlReporter.new(output).report(analysis)

    expect(YAML.safe_load(output.string, permitted_classes: [Symbol]))
      .to eq(analysis.to_h)
    expect(Eikopixel::Png::YamlIO).to have_received(:dump).with(analysis.to_h)
  end

  it "prints YAML metrics through the wrapper" do
    command = Eikopixel::Png::Commands::CheckCommand.new([], format: "yaml")
    allow(analysis).to receive(:metrics).and_return(metrics)
    allow(metrics).to receive(:to_yaml).and_raise("must use YamlIO.dump")
    output = StringIO.new

    allow(command).to receive(:puts) { |yaml| output.puts(yaml) }
    command.send(:show_metrics, analysis)

    expect(YAML.safe_load(output.string, permitted_classes: [Symbol]))
      .to eq(metrics)
    expect(Eikopixel::Png::YamlIO).to have_received(:dump).with(metrics).once
  end
end
