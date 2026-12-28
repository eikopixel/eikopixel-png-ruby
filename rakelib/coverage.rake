# frozen_string_literal: true

namespace :coverage do
  desc "Regenerate the static chunk coverage matrix"
  task :matrix do
    require_relative "../script/coverage_matrix"
    Eikopixel::Png::CoverageMatrix.new.write
  end
end

# The matrix records the gem version, so a version bump must regenerate it.
Rake::Task["release:prepare"].enhance(["coverage:matrix"])
