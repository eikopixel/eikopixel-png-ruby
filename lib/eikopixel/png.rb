# frozen_string_literal: true

require "bindata"
require "lens_core"
require "lutaml/model"
require "thor"

require_relative "png/version"
require_relative "png/context"

# Configure lutaml-model for YAML/JSON serialization.
#
# This is the one global this gem writes, and it writes it once, in the main
# Ractor, while the gem loads: adapter selection is process-wide third-party
# configuration, so it is GLOBAL READ-ONLY from every Ractor's point of view
# and no code path in this gem writes it again.
Lutaml::Model::Config.configure do |config|
  config.yaml_adapter_type = :yeptris
  config.json_adapter_type = :standard_json
end

module Eikopixel
  module Png
    class Error < StandardError; end
    class ValidationError < Error; end

    class ParseError < Error; end

    # The raster input model: reads a PNG file's bytes into a typed, walkable
    # Document and writes the same bytes back. It is loaded on first use, because
    # a consumer that only validates never needs it.
    autoload :Model, "eikopixel/png/model"

    # CLI argument errors - inherit from Thor::Error for Thor integration
    class CliArgumentError < Thor::Error; end

    class NoFilesSpecifiedError < CliArgumentError
      def message
        "No files specified. Usage: eikopixel-png check [OPTIONS] FILES"
      end
    end

    class UnknownProfileError < CliArgumentError
      attr_reader :profile_name, :available_profiles

      def initialize(profile_name, available_profiles)
        @profile_name = profile_name
        @available_profiles = available_profiles
        super(build_message)
      end

      def message
        "Unknown profile '#{profile_name}'. Available profiles: #{available_profiles.join(', ')}"
      end

      private

      def build_message
        "Unknown profile '#{profile_name}'. Available profiles: #{available_profiles.join(', ')}"
      end
    end

    class UnknownCommandError < Thor::Error
      attr_reader :command_name

      def initialize(command_name)
        @command_name = command_name
        super("Unknown command '#{command_name}'. Run 'eikopixel-png help' for usage information.")
      end
    end

    # Load BinData structures (Phase 2 - implemented)
    require_relative "png/bindata/chunk_structure"
    require_relative "png/bindata/png_file"
    require_relative "png/bindata/mng_file"
    require_relative "png/bindata/jng_file"

    # Load readers (Phase 2 - implemented)
    require_relative "png/readers/format_dispatch"
    require_relative "png/readers/streaming_reader"
    require_relative "png/readers/full_load_reader"

    # Load domain models (Phase 3 & 10 - implemented)
    require_relative "png/diagnostics/location"
    require_relative "png/diagnostics/finding"
    require_relative "png/models/decoded_chunk_data"
    require_relative "png/models/chunk"
    require_relative "png/models/validation_error"
    require_relative "png/models/chunk_info"
    require_relative "png/models/image_info"
    require_relative "png/models/compression_info"
    require_relative "png/models/file_info"
    require_relative "png/models/validation_result"
    require_relative "png/models/file_analysis"

    require_relative "png/diagnostics/catalog"
    require_relative "png/diagnostics/builder"

    # Load base validator and registry.
    # The registry loads every validator once, here, and publishes the
    # type-to-class table as a shareable constant.
    require_relative "png/validators/base_validator"
    require_relative "png/validators/chunk_registry"

    # Load the conformance answer (the Ractor-safe form of a result)
    require_relative "png/analysis"

    # Load services (Phase 9 - implemented)
    require_relative "png/services/validation_service"
    require_relative "png/services/profile_manager"
    require_relative "png/services/validation_cache"

    # Load analyzers (Phase 13 - Quick Win features)
    # Analyzers are lazy-loaded on-demand in validation_service.rb (Phase 3 optimization)
    # No upfront loading needed here

    # Load reporter factory only (Phase 2 optimization: lazy reporter loading)
    # Individual reporters are loaded on-demand by the factory
    require_relative "png/reporters/reporter_factory"

    # Load CLI (Phase 11 - implemented)
    require_relative "png/cli"
  end
end
