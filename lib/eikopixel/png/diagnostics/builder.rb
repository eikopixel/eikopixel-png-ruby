# frozen_string_literal: true

module Eikopixel
  module Png
    module Diagnostics
      # The single constructor for conformance diagnostics.
      #
      # Resolves a catalog requirement ID to its severity, kind and citation and
      # returns a Diagnostics::Finding carrying that identity. The message and
      # the dynamic data (location, expected/actual, field) stay separate from
      # the rule identity. An unknown ID raises Catalog::UnknownIdError.
      #
      # A Finding is plain, frozen and Ractor-shareable, so the whole validation
      # path can run in a worker Ractor; Models::ValidationError, the Lutaml
      # model the reports serialize, is materialized from it where lutaml-model
      # can run (Finding#to_model).
      module Builder
        DETAIL_KEYS = %i[chunk_type offset chunk_index field expected actual
                         profile].freeze

        module_function

        # @param id [String] catalog requirement ID
        # @param message [String] rendered finding text
        # @param citation_note [String, nil] appended to the citation label
        #   (the profile name for profile policy findings)
        # @param catalog [Catalog]
        # @param detail [Hash] chunk_type:, offset: (absolute byte offset),
        #   chunk_index:, field:, expected:, actual:, profile:
        # @return [Diagnostics::Finding]
        def build(id, message, citation_note: nil, catalog: Catalog.default,
                  **detail)
          unknown = detail.keys - DETAIL_KEYS
          raise ArgumentError, "unknown detail #{unknown.inspect}" if unknown.any?

          requirement = catalog.fetch(id)
          Diagnostics::Finding.new(
            severity: requirement.severity, message: message,
            error_type: requirement.kind, requirement_id: id,
            chunk_offset: detail[:offset], chunk_index: detail[:chunk_index],
            **detail.except(:offset, :chunk_index)
                     .transform_values { |v| v&.to_s },
            **citation_attributes(requirement.citation, citation_note)
          )
        end

        def citation_attributes(citation, note)
          return {} if citation.nil?

          spec = citation.specification
          label = "#{spec.name} #{spec.version}, section #{citation.section}: " \
                  "#{citation.title}"
          label += " (#{note})" if note
          { citation_uri: spec.url || "urn:png-conform:specification:#{spec.key}",
            citation_label: label }
        end
      end
    end
  end
end
