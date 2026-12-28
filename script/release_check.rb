# frozen_string_literal: true

# Guards the artifacts that stamp Eikopixel::Png::VERSION: the diagnostics
# goldens (producer.version in every report) and the committed lockfile's
# PATH gem line. The goldens are compared byte-wise by
# script/regenerate_diagnostic_goldens --check.
module ReleaseCheck
  PATH_VERSION = /^    eikopixel-png \(([^)]+)\)\s*$/

  module_function

  # Returns a list of stale artifacts; empty means current.
  def violations(version:, lockfile:)
    return [] unless File.file?(lockfile)

    recorded = File.read(lockfile)[PATH_VERSION, 1]
    return [] if recorded == version

    ["Gemfile.lock records eikopixel-png #{recorded || 'unversioned'}, " \
     "expected #{version}; run bundle exec rake release:prepare"]
  end
end
