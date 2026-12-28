# frozen_string_literal: true

module Eikopixel
  module Png
    module Models
      # Domain model representing a validation error or warning: the Lutaml
      # diagnostic the reports serialize.
      #
      # The finding itself is Diagnostics::Finding, the plain record the
      # validators produce and the one implementation of the shared (LensCore)
      # projection; this model carries the same fields for serialization and is
      # materialized from a finding with Finding#to_model.
      class ValidationError < Lutaml::Model::Serializable
        attribute :severity, :string
        attribute :message, :string
        attribute :chunk_type, :string
        attribute :chunk_offset, :integer
        attribute :error_type, :string
        attribute :expected, :string
        attribute :actual, :string
        attribute :requirement_id, :string
        attribute :chunk_index, :integer
        attribute :field, :string
        attribute :remediation, :string
        attribute :citation_uri, :string
        attribute :citation_label, :string
        attribute :profile, :string

        # Severity levels, as the finding record names them
        SEVERITY_ERROR = Diagnostics::Finding::SEVERITY_ERROR
        SEVERITY_WARNING = Diagnostics::Finding::SEVERITY_WARNING
        SEVERITY_INFO = Diagnostics::Finding::SEVERITY_INFO

        # Error types, as the finding record names them
        ERROR_TYPE_SIGNATURE = Diagnostics::Finding::ERROR_TYPE_SIGNATURE
        ERROR_TYPE_CRC = Diagnostics::Finding::ERROR_TYPE_CRC
        ERROR_TYPE_CHUNK_ORDER = Diagnostics::Finding::ERROR_TYPE_CHUNK_ORDER
        ERROR_TYPE_CHUNK_DATA = Diagnostics::Finding::ERROR_TYPE_CHUNK_DATA
        ERROR_TYPE_ZLIB = Diagnostics::Finding::ERROR_TYPE_ZLIB
        ERROR_TYPE_MISSING_CHUNK = Diagnostics::Finding::ERROR_TYPE_MISSING_CHUNK
        ERROR_TYPE_INVALID_VALUE = Diagnostics::Finding::ERROR_TYPE_INVALID_VALUE
        ERROR_TYPE_PROFILE = Diagnostics::Finding::ERROR_TYPE_PROFILE

        EXTRA_OPTIONS = %i[requirement_id chunk_index field remediation
                           citation_uri citation_label expected actual profile].freeze

        # Create error-level validation error
        def self.error(message, options = {})
          new(
            severity: SEVERITY_ERROR,
            message: message,
            chunk_type: options[:chunk_type],
            chunk_offset: options[:chunk_offset],
            error_type: options[:error_type],
            **options.slice(*EXTRA_OPTIONS),
          )
        end

        # Create warning-level validation error
        def self.warning(message, options = {})
          new(
            severity: SEVERITY_WARNING,
            message: message,
            chunk_type: options[:chunk_type],
            chunk_offset: options[:chunk_offset],
            error_type: options[:error_type],
            **options.slice(*EXTRA_OPTIONS),
          )
        end

        # Create info-level validation error
        def self.info(message, options = {})
          new(
            severity: SEVERITY_INFO,
            message: message,
            chunk_type: options[:chunk_type],
            chunk_offset: options[:chunk_offset],
            error_type: options[:error_type],
            **options.slice(*EXTRA_OPTIONS),
          )
        end

        # Check if this is an error
        def error?
          severity == SEVERITY_ERROR
        end

        # Check if this is a warning
        def warning?
          severity == SEVERITY_WARNING
        end

        # Check if this is info
        def info?
          severity == SEVERITY_INFO
        end

        # The finding this model carries: the same fields, as the immutable
        # record the shared diagnostic projection is implemented on.
        #
        # @return [Diagnostics::Finding]
        def to_finding
          Diagnostics::Finding.new(
            severity: severity, message: message, error_type: error_type,
            requirement_id: requirement_id, chunk_type: chunk_type,
            chunk_offset: chunk_offset, chunk_index: chunk_index,
            field: field, expected: expected, actual: actual,
            remediation: remediation, citation_uri: citation_uri,
            citation_label: citation_label, profile: profile
          )
        end

        # Shared-contract location, or nil when no byte offset is known.
        def location
          to_finding.location
        end

        # The immutable LensCore diagnostic; all structured fields derive here.
        def to_diagnostic
          to_finding.to_diagnostic
        end

        # Plain-hash (JSON-safe) form of the shared diagnostic.
        def to_lens_h
          to_finding.to_lens_h
        end

        # Human rendering through the shared renderer.
        def to_human(profile_id: "png")
          to_finding.to_human(profile_id: profile_id)
        end

        # Human lines for this finding from the shared renderer: headline,
        # location, message, fix, citation and context.
        def human_lines
          to_finding.human_lines
        end

        # The renderer's lines minus the headline and message, for reporters
        # that print their own severity-and-message line.
        def detail_lines
          to_finding.detail_lines
        end

        # Hash-style reader kept as a compatibility alias for the context
        # entries that used to be plain hashes (:severity, :message,
        # :chunk_type, :offset).
        def [](key)
          to_finding[key]
        end

        # Format for display (legacy, kept as a compatibility alias)
        def to_s
          to_finding.to_s
        end
      end
    end
  end
end
