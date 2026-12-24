# frozen_string_literal: true

require_relative "../analysis"
require_relative "../readers/format_dispatch"

module Eikopixel
  module Png
    module Services
      # Builds the conformance answer for one file from what the reader and the
      # validators produced.
      #
      # This is the Ractor-safe half of result building: it reads the chunk
      # records, the findings and the coverage tally and freezes them into an
      # Eikopixel::Png::Analysis, with no lutaml-model anywhere on the path, so
      # it runs inside a worker Ractor. The report model (image and compression
      # details, analyzer results, serialization) is ResultBuilder's job and is
      # built by the Ractor that reports.
      class AnalysisBuilder
        # The file type reported when the signature is not PNG, MNG or JNG.
        UNKNOWN_FILE_TYPE = Eikopixel::Png::Analysis::FILE_TYPE_UNKNOWN

        # The bytes a file's signature occupies.
        SIGNATURE_BYTES = 8

        # The bytes of framing (length, type, CRC) around one chunk's data.
        CHUNK_FRAMING_BYTES = 12

        # @param reader [Object] File reader (StreamingReader or FullLoadReader)
        # @param filepath [String, nil] File path, as the caller named it
        # @param context [Validators::ValidationContext] findings and format
        # @param chunks [Array<Readers::ChunkRecord>] chunks in file order
        # @param coverage [LensCore::Coverage, nil] what the validators checked
        def initialize(reader, filepath, context, chunks, coverage = nil)
          @reader = reader
          @filepath = filepath
          @context = context
          @chunks = chunks
          @coverage = coverage
        end

        # Build the conformance answer
        #
        # @return [Eikopixel::Png::Analysis]
        def build
          Eikopixel::Png::Analysis.new(
            file_path: @filepath,
            file_size: file_size,
            file_type: file_type,
            format: @context.detected_format,
            chunks: @chunks.map { |chunk| chunk_summary(chunk) },
            diagnostics: @context.errors,
            coverage: @coverage,
          )
        end

        private

        # File size from the reader, or from the chunk framing it recorded
        #
        # @return [Integer]
        def file_size
          if @reader.respond_to?(:file_size)
            @reader.file_size
          else
            SIGNATURE_BYTES + @chunks.sum { |chunk| CHUNK_FRAMING_BYTES + chunk.length }
          end
        end

        # The detected format's name, or UNKNOWN for an unrecognized signature
        #
        # @return [String]
        def file_type
          @context.detected_format&.name || UNKNOWN_FILE_TYPE
        end

        # The framing and CRC verdict of one chunk
        #
        # @param chunk [Readers::ChunkRecord]
        # @return [Eikopixel::Png::Analysis::Chunk]
        def chunk_summary(chunk)
          Eikopixel::Png::Analysis::Chunk.new(
            type: chunk.type, data_length: chunk.length, offset: chunk.abs_offset,
            crc: chunk.crc, valid_crc: chunk.crc_valid?
          )
        end
      end
    end
  end
end
