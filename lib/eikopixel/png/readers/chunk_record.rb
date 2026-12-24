# frozen_string_literal: true

require_relative "chunk_framing"

module Eikopixel
  module Png
    module Readers
      # One chunk of a PNG, MNG or JNG datastream, as the reader framed it.
      #
      # PNG chunk format (from the PNG specification):
      #   Length: 4 bytes (big-endian unsigned integer)
      #   Type:   4 bytes (4 ASCII characters)
      #   Data:   variable length (specified by the Length field)
      #   CRC:    4 bytes (CRC-32 of the Type and Data fields)
      #
      # This is the record the readers hand to the validators, the services and
      # the input model. It is plain Ruby on purpose: BinData memoizes
      # class-level state on first use and reads a class variable on every
      # instantiation, so a worker Ractor cannot instantiate a BinData
      # structure (Ractor::IsolationError). Reading in any Ractor is what the
      # Context architecture requires, so the read path uses this record.
      # Eikopixel::Png::BinData::ChunkStructure remains available to consumers
      # that want a writable BinData structure.
      #
      # @example Reading a chunk
      #   chunk = ChunkRecord.read(io)
      #   puts chunk.type        # => "IHDR"
      #   puts chunk.length      # => 13
      #   puts chunk.data.length # => 13
      #   puts chunk.crc         # => 0x9a76a1ae
      ChunkRecord = Struct.new(:data_length, :chunk_type, :chunk_data, :crc,
                               keyword_init: true) do
        class << self
          # Read one chunk frame from +io+.
          #
          # Raises EOFError at end of stream and IOError when the frame is
          # cut short, which are the conditions the callers treat as "the
          # stream ended inside a frame".
          #
          # @param io [IO] binary IO positioned at a chunk header
          # @return [ChunkRecord]
          def read(io)
            header = ChunkFraming.read_bytes(io, ChunkFraming::HEADER_BYTES)
            raise EOFError, "End of file reached" if header.empty?
            raise IOError, "data truncated" if header.bytesize < ChunkFraming::HEADER_BYTES

            length = header.unpack1("N")
            body = ChunkFraming.read_bytes(io, length + ChunkFraming::CRC_BYTES)
            if body.bytesize < length + ChunkFraming::CRC_BYTES
              raise IOError, "data truncated"
            end

            new(
              data_length: length,
              chunk_type: binary(header.byteslice(4, 4)),
              chunk_data: binary(body.byteslice(0, length)),
              crc: body.byteslice(length, ChunkFraming::CRC_BYTES).unpack1("N"),
            )
          end

          private

          # Chunk types and chunk data are bytes, never text.
          def binary(string)
            string.dup.force_encoding(Encoding::BINARY)
          end
        end

        # Standalone chunk records carry the file offset the reader assigned.
        attr_writer :source_offset

        # The CRC verdict a reader that validates while framing cached for
        # this chunk, or nil when it cached none. Readers set it so no caller
        # has to reach into the record's instance variables.
        attr_accessor :cached_crc_valid

        # Offset of this chunk in the file, or 0 when the reader assigned none.
        #
        # @return [Integer]
        def abs_offset
          @source_offset || 0
        end

        # Convenience accessor for chunk type
        #
        # @return [String] chunk type code
        def type
          chunk_type
        end

        # Convenience accessor for chunk data
        #
        # @return [String] chunk data
        def data
          chunk_data
        end

        # Convenience accessor for data length
        #
        # @return [Integer] data length
        def length
          data_length
        end

        # The expected CRC-32 value: the CRC of the type and data fields, per
        # the PNG specification.
        #
        # @return [Integer] the calculated CRC-32 value
        def calculated_crc
          Readers::ChunkFraming.crc32(chunk_type, chunk_data)
        end

        # Whether the stored CRC matches the calculated CRC
        #
        # A verdict the reader cached while framing is returned as is.
        #
        # @return [Boolean] true if CRC is valid, false otherwise
        def crc_valid?
          cached = cached_crc_valid
          return cached unless cached.nil?

          crc == calculated_crc
        end

        # Chunk type as a symbol for easier matching
        #
        # @return [Symbol] chunk type as symbol (e.g., :IHDR)
        def type_symbol
          chunk_type.to_sym
        end

        # Whether this is a critical chunk
        #
        # Critical chunks have an uppercase first letter in the type code
        # (bit 5 of the first byte is 0).
        #
        # @return [Boolean] true if critical chunk
        def critical?
          chunk_type[0].ord.nobits?(0x20)
        end

        # Whether this is an ancillary chunk
        #
        # @return [Boolean] true if ancillary chunk
        def ancillary?
          !critical?
        end

        # Whether this chunk is safe to copy
        #
        # Safe-to-copy chunks have a lowercase fourth letter (bit 5 of the
        # fourth byte is 1).
        #
        # @return [Boolean] true if safe to copy
        def safe_to_copy?
          chunk_type[3].ord.anybits?(0x20)
        end

        # Whether this is a private chunk
        #
        # Private chunks have a lowercase second letter (bit 5 of the second
        # byte is 1).
        #
        # @return [Boolean] true if private chunk
        def private?
          chunk_type[1].ord.anybits?(0x20)
        end

        # Human-readable chunk information
        #
        # @return [String] formatted chunk information
        def to_s
          format(
            "%s: %d bytes (CRC: 0x%08x %s)",
            chunk_type,
            data_length,
            crc,
            crc_valid? ? "OK" : "INVALID",
          )
        end

        # Detailed chunk information for debugging
        #
        # @return [Hash] chunk details
        def inspect_details
          {
            type: chunk_type,
            length: data_length,
            data_size: chunk_data.length,
            crc: format("0x%08x", crc),
            crc_valid: crc_valid?,
            critical: critical?,
            private: private?,
            safe_to_copy: safe_to_copy?,
          }
        end
      end
    end
  end
end
