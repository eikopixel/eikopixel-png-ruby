# frozen_string_literal: true

module Eikopixel
  module Png
    module Utils
      # Text normalization for values that cross the reporting boundary.
      #
      # Chunk types and chunk data are bytes, so a malformed input can hand a
      # binary string to a model that must serialize as UTF-8. Keep valid
      # UTF-8 untouched and drop bytes that cannot be represented, matching
      # the legacy report text.
      module Text
        module_function

        # Return a valid UTF-8 copy of a string, dropping invalid and
        # unconvertible bytes. Non-string and nil values pass through.
        #
        # @param value [Object] the value to normalize
        # @return [Object] a valid UTF-8 string, or the original non-string
        def utf8(value)
          return value unless value.is_a?(String)
          return value if value.encoding == Encoding::UTF_8 &&
            value.valid_encoding?

          value.encode(Encoding::UTF_8, invalid: :replace,
                                        undef: :replace, replace: "")
        rescue Encoding::InvalidByteSequenceError,
               Encoding::UndefinedConversionError
          value.dup.force_encoding(Encoding::UTF_8).scrub("")
        end
      end
    end
  end
end
