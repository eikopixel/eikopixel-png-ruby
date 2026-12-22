# frozen_string_literal: true

require "spec_helper"
require "stringio"
require "eikopixel/png/reporters/summary_reporter"
require "eikopixel/png/models/file_analysis"
require "eikopixel/png/models/image_info"
require "eikopixel/png/models/compression_info"
require "eikopixel/png/models/validation_result"

RSpec.describe Eikopixel::Png::Reporters::SummaryReporter do
  let(:output) { StringIO.new }
  let(:reporter) { described_class.new(output) }

  describe "#report" do
    context "with valid PNG file" do
      let(:image_info) do
        Eikopixel::Png::Models::ImageInfo.new(
          width: 32,
          height: 32,
          bit_depth: 1,
          color_type: "grayscale",
          interlaced: false,
          animated: false,
        )
      end

      let(:compression_info) do
        Eikopixel::Png::Models::CompressionInfo.new(
          compression_ratio: -28.1,
        )
      end

      let(:validation_result) do
        Eikopixel::Png::Models::ValidationResult.new(
          valid: true,
        )
      end

      let(:file_analysis) do
        Eikopixel::Png::Models::FileAnalysis.new(
          file_path: "test.png",
          file_size: 164,
          image_info: image_info,
          compression_info: compression_info,
          validation_result: validation_result,
        )
      end

      it "outputs pngcheck-compatible summary line" do
        reporter.report(file_analysis)
        expect(output.string).to include("test.png")
      end
    end

    context "with invalid PNG file" do
      let(:validation_result) do
        result = Eikopixel::Png::Models::ValidationResult.new(valid: false)
        result.error("Invalid signature")
        result
      end

      let(:file_analysis) do
        Eikopixel::Png::Models::FileAnalysis.new(
          file_path: "invalid.png",
          file_size: 100,
          validation_result: validation_result,
        )
      end

      it "outputs ERROR status" do
        reporter.report(file_analysis)

        expect(output.string).to match(/ERROR.*invalid\.png/)
      end
    end
  end
end
