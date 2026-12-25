# frozen_string_literal: true

require_relative "../readers/chunk_framing"
require_relative "../readers/full_load_reader"
require_relative "../readers/format_dispatch"
require_relative "chunk_processor"
require_relative "profile_manager"
require_relative "result_builder"
require_relative "analysis_builder"
require_relative "analysis_manager"

module Eikopixel
  module Png
    module Services
      # Main validation orchestration service
      #
      # This service coordinates the validation of PNG, MNG and JNG files by:
      # 1. Detecting the format from the file signature
      # 2. Processing chunks through ChunkProcessor
      # 3. Validating the detected format's chunk sequence requirements
      # 4. Building the complete FileAnalysis result
      #
      # The orchestrator follows a pipeline architecture:
      # File → Signature → Chunks → Sequence → Analysis → Result
      #
      class ValidationOrchestrator
        # chunks are the records the reader framed, in file order; the rest is
        # the orchestrator's own input.
        attr_reader :reader, :filepath, :options, :context, :chunks, :detected_format

        # Convenience method to validate a file by path
        #
        # The report model needs lutaml-model, so this is main-Ractor-only;
        # {analyze_file} answers the same conformance question in any Ractor.
        #
        # @param filepath [String] Path to PNG file
        # @param options [Hash] Optional CLI options
        # @return [FileAnalysis] Complete file analysis
        def self.validate_file(filepath, options = {})
          with_reader(filepath) { |reader| new(reader, filepath, options).validate }
        end

        # Convenience method to analyze a file by path
        #
        # @param filepath [String] Path to PNG file
        # @param options [Hash] Optional CLI options
        # @return [Eikopixel::Png::Analysis] the conformance answer
        def self.analyze_file(filepath, options = {})
          with_reader(filepath) { |reader| new(reader, filepath, options).analyze }
        end

        # Open a full-load reader for +filepath+ and close it afterwards
        #
        # @param filepath [String] Path to PNG file
        # @yield [reader] the reader
        # @return [Object] result of the block
        def self.with_reader(filepath)
          reader = Readers::FullLoadReader.new(filepath)
          begin
            yield reader
          ensure
            reader.close
          end
        end
        private_class_method :with_reader

        # Initialize validation orchestrator
        #
        # @param reader [Object] File reader (StreamingReader or FullLoadReader)
        # @param filepath [String, nil] Optional file path (for reporting)
        # @param options [Hash] CLI options for controlling behavior
        def initialize(reader, filepath = nil, options = {})
          @reader = reader
          @filepath = filepath
          @options = options
          @context = Validators::ValidationContext.new
          @chunks = []
          @detected_format = nil
        end

        # Validate the PNG file
        #
        # This is the main entry point for validation. It orchestrates
        # all validation stages in the correct order, then builds the report
        # model. Building that model needs lutaml-model, which cannot construct
        # a model in a worker Ractor, so #analyze is the entry point for a
        # worker Ractor.
        #
        # @return [FileAnalysis] Complete file analysis with all data
        # @raise [Eikopixel::Png::Error] in a worker Ractor, where the report
        #   model cannot be built
        def validate
          unless Eikopixel::Png.main_ractor?
            raise Eikopixel::Png::Error,
                  "#{self.class}#validate builds Eikopixel::Png::Models::" \
                  "FileAnalysis, a lutaml model, and lutaml-model cannot " \
                  "construct a model in a worker Ractor. Use #analyze, which " \
                  "answers the same conformance question in any Ractor."
          end

          coverage, = run_stages
          build_result.tap do |analysis|
            analysis.validation_result.coverage = coverage
          end
        end

        # Analyze the PNG file: the conformance question, answered
        #
        # The same stages as #validate, answering with the frozen, shareable
        # Eikopixel::Png::Analysis instead of the report model. Every piece of
        # state on this path is the reader's own, the validation context's own
        # or GLOBAL READ-ONLY, so this runs inside a worker Ractor.
        #
        # @return [Eikopixel::Png::Analysis]
        def analyze
          coverage, chunks = run_stages
          AnalysisBuilder.new(@reader, @filepath, @context, chunks, coverage).build
        end

        # All findings of error severity
        #
        # @return [Array<Diagnostics::Finding>]
        def errors
          @context.all_errors
        end

        # All findings of warning severity
        #
        # @return [Array<Diagnostics::Finding>]
        def warnings
          @context.all_warnings
        end

        # All findings of info severity
        #
        # @return [Array<Diagnostics::Finding>]
        def info_messages
          @context.all_info
        end

        private

        # Run every validation stage in order
        #
        # @return [Array(LensCore::Coverage, Array<Readers::ChunkRecord>)] what
        #   the validators checked, and the chunks they read
        def run_stages
          validate_signature
          tally = LensCore::Coverage::Tally.new(unit: "chunk")
          process_chunks(tally)
          validate_sequence
          validate_profile
          [tally.to_coverage, @chunks]
        end

        # Detect the file format from its signature
        #
        # Dispatches the 8-byte signature through FormatDispatch (PNG, MNG or
        # JNG) and records the detected format on the context. An unknown
        # signature gets its own cataloged diagnostic and no format, so no
        # format's required-chunk rules run against it.
        #
        # @return [void]
        def validate_signature
          sig = reader.signature
          @detected_format = Readers::FormatDispatch.detect(sig)
          @context.detected_format = @detected_format
          @context.store(:signature_checked, true)
          return if @detected_format

          @context.add_diagnostic(
            "all.signature.unknown",
            "Unrecognized file signature (not PNG, MNG or JNG)",
            chunk_type: "SIGNATURE", offset: 0, field: "signature",
            actual: sig.to_s.bytes.map { |b| format("%02x", b) }.join(" ")
          )
        end

        # Process all chunks using ChunkProcessor
        #
        # Delegates chunk validation to the ChunkProcessor which handles:
        # - Iterating through chunks
        # - Creating validators via ChunkRegistry
        # - Collecting validation results
        #
        # @return [void]
        def process_chunks(tally)
          processor = ChunkProcessor.new(@reader, @context, @options)
          processor.process do |chunk|
            @chunks << chunk
            type = chunk.chunk_type.to_s.dup.force_encoding(Encoding::UTF_8)
            tally.seen(type.valid_encoding? ? type : type.dump)
          end
          report_framing_error
        end

        # Report a declared chunk length the reader refused to read
        #
        # The reader stops before allocating for a length above the format
        # limit or beyond the remaining bytes, so the finding is identical on
        # every host.
        #
        # @return [void]
        def report_framing_error
          error = reader.framing_error if reader.respond_to?(:framing_error)
          return unless error

          detail = { offset: error.offset, chunk_index: error.chunk_index,
                     field: "length", actual: error.declared_length }
          case error.rule
          when :truncated_header
            @context.add_diagnostic(
              "all.chunk.truncated", "Truncated chunk header",
              offset: error.offset, chunk_index: error.chunk_index,
              field: "header", expected: "8 bytes"
            )
          when :exceeds_limit
            @context.add_diagnostic(
              "all.chunk.length-exceeds-limit",
              "Chunk length #{error.declared_length} exceeds the maximum " \
              "#{Readers::ChunkFraming::MAX_LENGTH}",
              expected: "0-#{Readers::ChunkFraming::MAX_LENGTH}", **detail,
            )
          else
            @context.add_diagnostic(
              "all.chunk.length-exceeds-data",
              "Chunk length #{error.declared_length} exceeds the " \
              "#{error.available - Readers::ChunkFraming::CRC_BYTES} data " \
              "bytes remaining",
              expected: "0-#{error.available - Readers::ChunkFraming::CRC_BYTES}",
              **detail,
            )
          end
        end

        # Validate the detected format's top-level sequence requirements
        #
        # - PNG: IHDR first, IEND last, at least one IDAT
        # - MNG: MHDR first, MEND last
        # - JNG: JHDR first, IEND last, at least one JDAT
        #
        # An unrecognized signature has no sequence rules.
        #
        # @return [void]
        def validate_sequence
          case @detected_format&.key
          when :png then validate_png_sequence
          when :mng then validate_mng_sequence
          when :jng then validate_jng_sequence
          end
        end

        def validate_png_sequence
          index = chunk_index("IHDR")
          if index.nil?
            @context.add_diagnostic(
              "png.IHDR.missing", "Missing IHDR chunk (must be first)",
              chunk_type: "IHDR"
            )
          elsif index.positive?
            @context.add_diagnostic(
              "png.IHDR.first-chunk", "IHDR must be the first chunk",
              **located("IHDR", index)
            )
          end

          index = chunk_index("IEND", last: true)
          if index.nil?
            @context.add_diagnostic(
              "png.IEND.missing", "Missing IEND chunk (must be last)",
              chunk_type: "IEND"
            )
          elsif index != @chunks.size - 1
            @context.add_diagnostic(
              "png.IEND.last-chunk", "IEND must be the last chunk",
              **located("IEND", index)
            )
          end

          return if chunk_index("IDAT")

          @context.add_diagnostic(
            "png.IDAT.missing", "Missing IDAT chunk (at least one required)",
            chunk_type: "IDAT"
          )
        end

        def validate_mng_sequence
          index = chunk_index("MHDR")
          if index.nil?
            @context.add_diagnostic(
              "mng.MHDR.missing", "Missing MHDR chunk (must be first)",
              chunk_type: "MHDR"
            )
          elsif index.positive? && !reported?("mng.MHDR.first-chunk")
            @context.add_diagnostic(
              "mng.MHDR.first-chunk", "MHDR must be the first chunk in MNG file",
              **located("MHDR", index)
            )
          end

          index = chunk_index("MEND", last: true)
          if index.nil?
            @context.add_diagnostic(
              "mng.MEND.missing", "Missing MEND chunk (must be last)",
              chunk_type: "MEND"
            )
          elsif index != @chunks.size - 1
            @context.add_diagnostic(
              "mng.MEND.last-chunk", "MEND must be the last chunk",
              **located("MEND", index)
            )
          end
        end

        def validate_jng_sequence
          index = chunk_index("JHDR")
          if index.nil?
            @context.add_diagnostic(
              "jng.JHDR.missing", "Missing JHDR chunk (must be first)",
              chunk_type: "JHDR"
            )
          elsif index.positive? && !reported?("jng.JHDR.first-chunk")
            @context.add_diagnostic(
              "jng.JHDR.first-chunk",
              "JHDR must be the first chunk in JNG datastream",
              **located("JHDR", index),
            )
          end

          index = chunk_index("IEND", last: true)
          if index.nil?
            @context.add_diagnostic(
              "jng.IEND.missing", "Missing IEND chunk (must be last)",
              chunk_type: "IEND"
            )
          elsif index != @chunks.size - 1
            @context.add_diagnostic(
              "jng.IEND.last-chunk", "IEND must be the last chunk",
              **located("IEND", index)
            )
          end

          return if chunk_index("JDAT")

          @context.add_diagnostic(
            "jng.JDAT.missing", "Missing JDAT chunk (at least one required)",
            chunk_type: "JDAT"
          )
        end

        # Position of the first (or last) chunk of a type in file order
        #
        # @return [Integer, nil]
        # Validate the selected profile's chunk policy
        #
        # The profile is consumer policy (eikopixel/eikopixel-png-ruby#34): metanorma
        # flavors declare their own PNG requirements, and the gem's built-in
        # and YAML profiles remain selectable by name. With no profile
        # selected there is no enforcement.
        #
        # @return [void]
        def validate_profile
          definition = resolve_profile
          return unless definition

          label = definition[:name] || definition["name"] ||
            @options[:profile].to_s

          policy(definition, :required_chunks).each do |type|
            next unless chunk_index(type).nil?

            @context.add_diagnostic("profile.file.required-missing", "Missing required chunk: #{type}", chunk_type: type, profile: label)
          end

          policy(definition, :prohibited_chunks).each do |type|
            index = chunk_index(type)
            next if index.nil?

            @context.add_diagnostic("profile.file.prohibited-present", "Prohibited chunk present: #{type}", chunk_type: type, profile: label)
          end
        end

        # Resolve the profile selection to its definition
        #
        # Accepts nil (no enforcement), :none/"none", an inline definition
        # Hash, or the name of a built-in/YAML profile.
        #
        # @return [Hash, nil]
        # @raise [Eikopixel::Png::UnknownProfileError] when a named profile
        #   does not exist
        def resolve_profile
          selected = @options[:profile]
          return nil if selected.nil? || selected.to_s == "none"
          return selected if selected.is_a?(Hash)

          ProfileManager.get_profile(selected.to_s) ||
            raise(Eikopixel::Png::UnknownProfileError.new(
                    selected, ProfileManager.available_profiles
                  ))
        end

        def policy(definition, key)
          Array(definition[key.to_s] || definition[key])
        end

        def chunk_index(type, last: false)
          finder = last ? :rindex : :index
          @chunks.public_send(finder) { |c| c.chunk_type.to_s == type }
        end

        # Location detail for a chunk found at an unexpected position
        def located(type, index)
          { chunk_type: type, chunk_index: index,
            offset: @chunks[index].abs_offset }
        end

        # Whether a chunk validator already reported this requirement
        def reported?(id)
          @context.errors.any? { |e| e.requirement_id == id }
        end

        # Build complete FileAnalysis with validation results and analyzer data
        #
        # Coordinates ResultBuilder and AnalysisManager to produce the final result
        #
        # @return [FileAnalysis] Complete analysis model
        def build_result
          result_builder = ResultBuilder.new(@reader, @filepath, @context,
                                             @chunks, @options)
          file_analysis = result_builder.build

          # Run analyzers through AnalysisManager
          analysis_manager = AnalysisManager.new(@options)
          analysis_manager.enrich(file_analysis)

          file_analysis
        end
      end
    end
  end
end
