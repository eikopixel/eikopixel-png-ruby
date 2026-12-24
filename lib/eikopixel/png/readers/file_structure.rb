# frozen_string_literal: true

require_relative "chunk_record"
require_relative "chunk_framing"
require_relative "format_dispatch"

module Eikopixel
  module Png
    module Readers
      # The signature and chunk sequence of one PNG, MNG or JNG file, as
      # Eikopixel::Png::Readers::FullLoadReader read it.
      #
      # Like ChunkRecord, this is plain Ruby rather than a BinData structure:
      # reading has to work in any Ractor, and BinData's structures memoize
      # class-level state that a worker Ractor cannot write. The interface
      # matches Eikopixel::Png::BinData::PngFile, which stays available to
      # consumers that want a writable BinData structure.
      class FileStructure
        # The PNG signature: the 8 bytes every PNG file starts with.
        PNG_SIGNATURE = FormatDispatch::PNG.signature

        # Signature and chunk accessors
        attr_reader :signature, :chunks

        # @param signature [String] the 8 bytes the file starts with
        # @param chunks [Array<ChunkRecord>] chunks in file order
        def initialize(signature:, chunks: [])
          @signature = signature.dup.force_encoding(Encoding::BINARY)
          @chunks = chunks
        end

        class << self
          # Read a signature and every complete chunk frame from +io+.
          #
          # A trailing partial frame ends the stream without raising: the
          # chunks read before it are returned, which is what the reader's
          # framing checks report separately.
          #
          # @param io [IO] binary IO positioned at the file signature
          # @return [FileStructure]
          def read(io)
            signature = ChunkFraming.read_bytes(io, SIGNATURE_BYTES)
            raise IOError, "data truncated" if signature.bytesize < SIGNATURE_BYTES

            new(signature: signature, chunks: read_chunks(io))
          end

          private

          # The 8 bytes a PNG, MNG or JNG signature occupies.
          SIGNATURE_BYTES = 8
          private_constant :SIGNATURE_BYTES

          def read_chunks(io)
            [].tap do |chunks|
              loop do
                chunk = begin
                  ChunkRecord.read(io)
                rescue IOError # includes EOFError
                  nil
                end
                break if chunk.nil?

                chunks << chunk
              end
            end
          end
        end

        # Whether the signature is the PNG signature
        #
        # @return [Boolean] true if signature matches the PNG specification
        def valid_signature?
          signature == PNG_SIGNATURE
        end

        # The signature as a hex string, for debugging
        #
        # @return [String] signature in hex format
        def signature_hex
          signature.bytes.map { |b| format("%02x", b) }.join(" ")
        end

        # Find a chunk by type
        #
        # @param type [String, Symbol] chunk type (e.g. "IHDR" or :IHDR)
        # @return [ChunkRecord, nil] the first matching chunk or nil
        def find_chunk(type)
          type_str = type.to_s
          chunks.find { |chunk| chunk.type == type_str }
        end

        # Find all chunks of a type
        #
        # @param type [String, Symbol] chunk type
        # @return [Array<ChunkRecord>] all matching chunks
        def find_chunks(type)
          type_str = type.to_s
          chunks.select { |chunk| chunk.type == type_str }
        end

        # The IHDR chunk (image header)
        #
        # @return [ChunkRecord, nil]
        def ihdr
          find_chunk("IHDR")
        end

        # The IEND chunk (image end)
        #
        # @return [ChunkRecord, nil]
        def iend
          find_chunk("IEND")
        end

        # All IDAT chunks (image data)
        #
        # @return [Array<ChunkRecord>]
        def idats
          find_chunks("IDAT")
        end

        # The PLTE chunk (palette)
        #
        # @return [ChunkRecord, nil]
        def plte
          find_chunk("PLTE")
        end

        # Whether this reads as a structurally valid PNG: PNG signature, IHDR
        # first and IEND last.
        #
        # @return [Boolean] true if the basic structure is valid
        def structurally_valid?
          return false unless valid_signature?
          return false if chunks.empty?
          return false unless chunks.first.type == "IHDR"
          return false unless chunks.last.type == "IEND"

          true
        end

        # The chunk types in file order
        #
        # @return [Array<String>]
        def chunk_sequence
          chunks.map(&:type)
        end

        # How many chunks of each type the file carries
        #
        # @return [Hash<String, Integer>]
        def chunk_counts
          chunks.each_with_object(Hash.new(0)) do |chunk, counts|
            counts[chunk.type] += 1
          end
        end

        # Whether every chunk's CRC matches its content
        #
        # @return [Boolean]
        def all_crcs_valid?
          chunks.all?(&:crc_valid?)
        end

        # The chunks whose CRC does not match
        #
        # @return [Array<ChunkRecord>]
        def invalid_crc_chunks
          chunks.reject(&:crc_valid?)
        end

        # File summary information
        #
        # @return [Hash] summary of the file structure
        def summary
          {
            signature_valid: valid_signature?,
            chunk_count: chunks.length,
            chunk_types: chunk_counts,
            structurally_valid: structurally_valid?,
            all_crcs_valid: all_crcs_valid?,
          }
        end
      end
    end
  end
end
