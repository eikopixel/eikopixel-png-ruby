# frozen_string_literal: true

require "bundler/gem_tasks"
require "rspec/core/rake_task"
require "rubocop/rake_task"
require_relative "lib/eikopixel/png/version"
require_relative "script/release_check"

RSpec::Core::RakeTask.new(:spec)
RuboCop::RakeTask.new

namespace :golden_reports do
  desc "Regenerate YAML and JSON reporter goldens (review byte changes before committing)"
  task :regenerate do
    sh({ "REGENERATE_REPORT_GOLDENS" => "1" }, "bundle", "exec", "rspec",
       "spec/eikopixel/png/golden_reports_spec.rb")
  end
end

namespace :diagnostics do
  desc "Verify checked-in diagnostics goldens without writing files"
  task :check do
    ruby "script/regenerate_diagnostic_goldens", "--check"
  end
end

namespace :release do
  desc "Regenerate the version-stamped goldens and lockfile for the current version"
  task :prepare do
    ruby "script/regenerate_diagnostic_goldens", "--write"
    sh "bundle", "install"
  end

  desc "Fail when a version-stamped artifact lags lib/eikopixel/png/version.rb"
  task :check do
    violations = ReleaseCheck.violations(
      version: Eikopixel::Png::VERSION,
      lockfile: File.expand_path("Gemfile.lock", __dir__),
    )
    abort violations.join("\n") unless violations.empty?

    ruby "script/regenerate_diagnostic_goldens", "--check"
    puts "release:check: goldens and Gemfile.lock match " \
         "Eikopixel::Png::VERSION #{Eikopixel::Png::VERSION}"
  end
end

task default: %i[spec rubocop diagnostics:check]
