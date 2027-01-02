# frozen_string_literal: true

require_relative "location"
require_relative "../utils/text"

module Eikopixel
  module Png
    module Diagnostics
      # One conformance finding: what a validator reported, with the identity
      # the catalog gives it (severity, kind, citation), its message and the
      # location and values it concerns.
      #
      # A Finding is plain Ruby, frozen and Ractor-shareable, so validation can
      # run inside a worker Ractor and hand its findings out. This is the
      # record the validators and the validation context deal in, and the one
      # implementation of the shared (LensCore) diagnostic projection.
      #
      # Models::ValidationError is the Lutaml model the reports serialize. It
      # is materialized from a Finding with {#to_model}, in the Ractor that
      # asks: lutaml-model cannot construct a model in a worker Ractor.
      #
      # @example Reporting a finding
      #   finding = Diagnostics::Builder.build("png.IEND.last-chunk", message,
      #                                        chunk_type: "IEND", offset: 8)
      #   finding.severity          # => "error"
      #   finding.requirement_id    # => "png.IEND.last-chunk"
      #   finding.to_lens_h         # => the shared diagnostic, as a Hash
      class Finding
        # Severity levels
        SEVERITY_ERROR = "error"
        SEVERITY_WARNING = "warning"
        SEVERITY_INFO = "info"

        # Error types
        ERROR_TYPE_SIGNATURE = "signature"
        ERROR_TYPE_CRC = "crc"
        ERROR_TYPE_CHUNK_ORDER = "chunk_order"
        ERROR_TYPE_CHUNK_DATA = "chunk_data"
        ERROR_TYPE_ZLIB = "zlib"
        ERROR_TYPE_MISSING_CHUNK = "missing_chunk"
        ERROR_TYPE_INVALID_VALUE = "invalid_value"
        ERROR_TYPE_PROFILE = "profile"

        # Hash-style reader keys kept from the plain-hash context entries the
        # validators used to store (:severity, :message, :chunk_type, :offset).
        LEGACY_KEYS = { message: :message, chunk_type: :chunk_type,
                        offset: :chunk_offset }.freeze

        attr_reader :severity, :message, :requirement_id, :error_type,
                    :chunk_type, :chunk_offset, :chunk_index, :field,
                    :expected, :actual, :remediation, :citation_uri,
                    :citation_label, :profile

        # @param severity [String] error, warning or info, from the catalog
        # @param message [String] rendered finding text
        # @param requirement_id [String, nil] catalog requirement ID
        # @param error_type [String, nil] the catalog kind
        # @param chunk_type [String, nil] chunk type code the finding concerns
        # @param chunk_offset [Integer, nil] absolute byte offset
        # @param chunk_index [Integer, nil] zero-based index of the chunk
        # @param field [String, nil] the field the finding concerns
        # @param expected [String, nil] what the specification requires
        # @param actual [String, nil] what the file carries
        # @param remediation [String, nil] how to fix the file
        # @param citation_uri [String, nil] specification URI
        # @param citation_label [String, nil] human citation label
        # @param profile [String, nil] profile for a policy finding
        # rubocop:disable-next Metrics/ParameterLists -- a finding carries every field the diagnostic model has
        def initialize(severity:, message:, requirement_id: nil,
                       error_type: nil, chunk_type: nil, chunk_offset: nil,
                       chunk_index: nil, field: nil, expected: nil,
                       actual: nil, remediation: nil, citation_uri: nil,
                       citation_label: nil, profile: nil)
          @severity = severity
          @message = message
          @requirement_id = requirement_id
          @error_type = error_type
          @chunk_type = chunk_type
          @chunk_offset = chunk_offset
          @chunk_index = chunk_index
          @field = field
          @expected = expected
          @actual = actual
          @remediation = remediation
          @citation_uri = citation_uri
          @citation_label = citation_label
          @profile = profile
          # A finding is immutable and shareable from the moment it exists, so
          # the Ractor that built it may publish it.
          Ractor.make_shareable(self)
        end

        # Whether this is an error
        def error?
          severity == SEVERITY_ERROR
        end

        # Whether this is a warning
        def warning?
          severity == SEVERITY_WARNING
        end

        # Whether this is informational
        def info?
          severity == SEVERITY_INFO
        end

        # Shared-contract location, or nil when no byte offset is known.
        def location
          return nil if chunk_offset.nil?

          Location.new(
            byte_offset: chunk_offset, chunk_type: chunk_type,
            chunk_index: chunk_index, field: field
          )
        end

        # The immutable LensCore diagnostic; all structured fields derive here.
        def to_diagnostic
          LensCore::Diagnostic.new(
            severity: text(severity), kind: text(error_type || "validation"),
            requirement_id: text(requirement_id ||
              "png.#{error_type || 'unspecified'}"),
            message: text(message), remediation: text(remediation),
            citations: lens_citations, context: lens_context,
            location: location&.to_lens
          )
        end

        # Plain-hash (JSON-safe) form of the shared diagnostic.
        def to_lens_h
          to_diagnostic.to_h
        end

        # Human rendering through the shared renderer.
        def to_human(profile_id: "png")
          LensCore::Renderers::Human.render(
            LensCore::Report.new(
              producer: LensCore::Producer.new(name: "eikopixel-png",
                                               version: VERSION),
              profile: LensCore::Profile.new(id: profile_id),
              diagnostics: [to_diagnostic], valid: !error?
            ),
          )
        end

        # Human lines for this finding from the shared renderer: headline,
        # location, message, fix, citation and context.
        def human_lines
          LensCore::Renderers::Human.entry(to_diagnostic)
        end

        # The renderer's lines minus the headline and message, for reporters
        # that print their own severity-and-message line.
        def detail_lines
          human = LensCore::Renderers::Human
          diagnostic = to_diagnostic
          [*("  at #{human.place(diagnostic.location)}" if diagnostic.location),
           *("  fix: #{diagnostic.remediation}" if diagnostic.remediation),
           *diagnostic.citations.map { |c| human.citation_line(c) },
           *human.context_line(diagnostic.context)]
        end

        # Hash-style reader kept as a compatibility alias for the context
        # entries that used to be plain hashes.
        def [](key)
          return severity&.to_sym if key == :severity

          public_send(LEGACY_KEYS.fetch(key, key))
        end

        # The Lutaml diagnostic model for the reports.
        #
        # lutaml-model cannot construct a model inside a worker Ractor, so this
        # is main-Ractor-only; everything above it is not.
        #
        # @return [Models::ValidationError]
        def to_model
          Models::ValidationError.new(
            severity: text(severity), message: text(message),
            error_type: text(error_type), requirement_id: text(requirement_id),
            chunk_type: text(chunk_type), chunk_offset: chunk_offset,
            chunk_index: chunk_index, field: text(field),
            expected: text(expected), actual: text(actual),
            remediation: text(remediation), citation_uri: text(citation_uri),
            citation_label: text(citation_label), profile: text(profile)
          )
        end

        # Format for display (legacy, kept as a compatibility alias)
        def to_s
          parts = []
          parts << "[#{severity.upcase}]"
          parts << chunk_type if chunk_type
          parts << format("at 0x%05x", chunk_offset) if chunk_offset
          parts << message
          parts.join(" ")
        end

        private

        def lens_citations
          return [] if citation_uri.nil?

          [LensCore::Citation.new(uri: text(citation_uri),
                                  label: text(citation_label))]
        end

        # Profile policy findings have no byte position, so the profile and
        # chunk type travel as context instead of a location.
        def lens_context
          { "expected" => text(expected), "actual" => text(actual),
            "profile" => text(profile),
            "chunk_type" => (text(chunk_type) if location.nil?) }.compact
        end

        def text(value)
          Utils::Text.utf8(value)
        end
      end
    end
  end
end
