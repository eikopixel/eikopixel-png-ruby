# frozen_string_literal: true

module Eikopixel
  module Png
    # The conformance answer for one file, as plain frozen data.
    #
    # This is the Ractor-safe form of a validation result. It carries the chunk
    # framing the reader produced, the findings the validators reported and the
    # coverage they tallied, and nothing that needs lutaml-model to build, so a
    # worker Ractor can validate a file and publish the answer:
    #
    #   Ractor.new(path) do |file|
    #     Eikopixel::Png::Services::ValidationService
    #       .new(Eikopixel::Png::Readers::FullLoadReader.new(file), file).analyze
    #   end
    #
    # Models::FileAnalysis is the reporting model — image and compression
    # details, analyzer results, YAML/JSON serialization. It is a lutaml model,
    # and lutaml-model cannot construct a model in a worker Ractor, so it is
    # built by the Ractor that reports (ValidationService#validate).
    class Analysis
      # One chunk of the analyzed file: the framing and the CRC verdict, which
      # is all a conformance answer needs. The chunk's bytes stay with the
      # reader that framed them.
      Chunk = Struct.new(:type, :data_length, :offset, :crc, :valid_crc,
                         keyword_init: true) do
        def initialize(*args, **attributes)
          super
          freeze
        end
      end

      # The file type reported when the signature is not PNG, MNG or JNG.
      FILE_TYPE_UNKNOWN = "UNKNOWN"

      attr_reader :file_path, :file_size, :file_type, :format, :chunks,
                  :diagnostics, :coverage

      # @param file_path [String, nil] path as the caller named it
      # @param file_size [Integer] file size in bytes
      # @param file_type [String] PNG, MNG, JNG or UNKNOWN
      # @param format [Readers::FormatDispatch::Format, nil] detected format
      # @param chunks [Array<Chunk>] chunks in file order
      # @param diagnostics [Array<Diagnostics::Finding>] every finding, in the
      #   order the validators reported them
      # @param coverage [LensCore::Coverage, nil] what the validators checked
      def initialize(file_path:, file_size:, file_type:, format:, chunks:,
                     diagnostics:, coverage: nil)
        @file_path = file_path
        @file_size = file_size
        @file_type = file_type
        @format = format
        @chunks = chunks
        @diagnostics = diagnostics
        @coverage = coverage
        Ractor.make_shareable(self)
      end

      # Whether the file conforms: no finding of error severity.
      #
      # @return [Boolean]
      def valid?
        diagnostics.none?(&:error?)
      end

      # The findings of error severity
      #
      # @return [Array<Diagnostics::Finding>]
      def errors
        diagnostics.select(&:error?)
      end

      # The findings of warning severity
      #
      # @return [Array<Diagnostics::Finding>]
      def warnings
        diagnostics.select(&:warning?)
      end

      # The findings of info severity
      #
      # @return [Array<Diagnostics::Finding>]
      def infos
        diagnostics.select(&:info?)
      end

      # The chunk types in file order
      #
      # @return [Array<String>]
      def chunk_types
        chunks.map(&:type)
      end

      # How many chunks the file carries
      #
      # @return [Integer]
      def chunk_count
        chunks.length
      end
    end
  end
end
