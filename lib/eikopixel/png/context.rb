# frozen_string_literal: true

require "monitor"

module Eikopixel
  module Png
    # CONTEXT: the state that belongs to one Ractor and is never shared.
    #
    # The Context architecture (CONTEXT-ARCHITECTURE.md): every piece of
    # module- and class-level state in this gem is exactly one of
    #
    # GLOBAL READ-ONLY:: built once while the gem loads, deep-frozen with
    #                   +Ractor.make_shareable+ and read by every Ractor
    #                   (Diagnostics::Catalog::DEFAULT,
    #                   Services::ProfileManager::PROFILES,
    #                   Validators::ChunkRegistry::VALIDATORS); or
    # CONTEXT:: per Ractor, never shared unless explicitly useful and safe.
    #                   That is what this class holds, one named slot per
    #                   piece of per-run state, built by the Ractor that first
    #                   asks for it.
    #
    # Anything else is forbidden: a worker Ractor that sets a class-level
    # instance variable raises +Ractor::IsolationError+, and one that reads a
    # class-level instance variable holding an unshareable object raises too.
    #
    # Reach the calling Ractor's context through +Eikopixel::Png.context+:
    #
    #   Eikopixel::Png.context.configuration
    #   Eikopixel::Png.context.validation_cache
    #
    # On Ruby 3.4+ a slot lives in Ractor-local storage for the whole Ractor,
    # and every thread and fiber of that Ractor shares it, which is why a slot
    # several threads may fill at once is created under a guard. The pre-3.4
    # fallback is +Thread.current[]+, which is fiber-local, so a slot is
    # narrower there; the guarantee that no Ractor reaches another Ractor's
    # slot holds either way.
    class Context
      # The Ractor-local storage key this context is stored under.
      STORE_KEY = :eikopixel_png_context
      private_constant :STORE_KEY

      class << self
        # The Context of the Ractor making the call.
        #
        # @return [Context]
        def current
          local_store[STORE_KEY] ||= new
        end

        private

        # `Ractor.current[]` is Ruby 3.4+; `Thread.current[]` is the pre-3.4
        # fallback.
        def local_store
          Ractor.current.respond_to?(:[]) ? Ractor.current : Thread.current
        end
      end

      def initialize
        @guard = Monitor.new
        @slots = {}
      end

      # ---- named slots ---------------------------------------------------

      # This Ractor's application configuration.
      #
      # @return [Configuration]
      def configuration
        fetch(:configuration) { Configuration.new }
      end

      # Replace this Ractor's configuration.
      #
      # @param configuration [Configuration]
      def configuration=(configuration)
        store(:configuration, configuration)
      end

      # This Ractor's validation cache.
      #
      # @return [Services::ValidationCache]
      def validation_cache
        fetch(:validation_cache) { Services::ValidationCache.new }
      end

      # Replace this Ractor's validation cache.
      #
      # @param cache [Services::ValidationCache]
      def validation_cache=(cache)
        store(:validation_cache, cache)
      end

      # This Ractor's profile manager.
      #
      # @return [Services::ProfileManager]
      def profile_manager
        fetch(:profile_manager) { Services::ProfileManager.new }
      end

      # Replace this Ractor's profile manager.
      #
      # @param profile_manager [Services::ProfileManager]
      def profile_manager=(profile_manager)
        store(:profile_manager, profile_manager)
      end

      # ---- generic slots -------------------------------------------------

      # The value in +key+'s slot, building it with the block the first time
      # this Ractor asks. The block runs at most once per Ractor, so what it
      # returns belongs to this Ractor alone and may be freely mutable.
      #
      # A slot whose value may be nil cannot use this: ask +key?+, read +[]+
      # and call +store+ instead.
      #
      # @param key [Symbol] slot name
      # @return [Object]
      def fetch(key)
        @guard.synchronize do
          @slots[key] ||= yield
        end
      end

      # The value in +key+'s slot, or nil when this Ractor has not filled it.
      #
      # @param key [Symbol] slot name
      def [](key)
        @slots[key]
      end

      # Whether this Ractor has filled +key+'s slot.
      #
      # @param key [Symbol] slot name
      def key?(key)
        @slots.key?(key)
      end

      # Fill +key+'s slot in this Ractor only.
      #
      # @param key [Symbol] slot name
      # @param value [Object]
      def store(key, value)
        @guard.synchronize { @slots[key] = value }
      end

      # Forget +key+'s slot in this Ractor only.
      #
      # @param key [Symbol] slot name
      def delete(key)
        @guard.synchronize { @slots.delete(key) }
      end

      # Forget every slot of this Ractor, so the next call rebuilds them.
      def reset!
        @guard.synchronize { @slots.clear }
        self
      end
    end

    class << self
      # The Context of the Ractor making the call: where per-Ractor state
      # lives. See {Context}.
      #
      # @return [Context]
      def context
        Context.current
      end

      # Whether the caller runs in the main Ractor. Ractor.main? arrived in
      # Ruby 3.4; this gem supports older Rubies, so the predicate is spelled
      # out (0.2.2 called Ractor.main? and every validate on Ruby 3.0-3.3
      # raised NoMethodError).
      def main_ractor?
        Ractor.current == Ractor.main
      end
    end
  end
end
