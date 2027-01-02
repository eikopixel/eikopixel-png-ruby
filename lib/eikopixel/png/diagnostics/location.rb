# frozen_string_literal: true

require_relative "../utils/text"

module Eikopixel
  module Png
    module Diagnostics
      # PNG-native location: byte offset plus optional chunk type, chunk index
      # and field. Projects onto the shared "binary" location; the field has no
      # shared coordinate, so it travels as the "field" location extension.
      class Location
        attr_reader :byte_offset, :chunk_type, :chunk_index, :field

        def initialize(byte_offset:, chunk_type: nil, chunk_index: nil,
                       field: nil)
          @byte_offset = byte_offset
          @chunk_type = chunk_type
          @chunk_index = chunk_index
          @field = field
          freeze
        end

        def to_lens
          LensCore::Location.binary(
            byte_offset: byte_offset,
            record_index: chunk_index,
            record_type: Utils::Text.utf8(chunk_type),
            extensions: lens_extensions,
          )
        end

        def ==(other)
          other.is_a?(self.class) && other.to_a == to_a
        end
        alias eql? ==

        def hash
          to_a.hash
        end

        protected

        def to_a
          [byte_offset, chunk_type, chunk_index, field]
        end

        private

        def lens_extensions
          return {} if field.nil?

          { "field" => Utils::Text.utf8(field) }
        end
      end
    end
  end
end
