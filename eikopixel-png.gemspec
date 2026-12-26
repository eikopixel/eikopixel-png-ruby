# frozen_string_literal: true

require_relative "lib/eikopixel/png/version"

Gem::Specification.new do |spec|
  spec.name = "eikopixel-png"
  spec.version = Eikopixel::Png::VERSION
  spec.authors = ["Ribose Inc."]
  spec.email = ["open.source@ribose.com"]

  spec.summary = "Pure Ruby PNG/MNG/JNG validity checker with profile support"
  spec.description = <<~HEREDOC
    Eikopixel::Png provides a comprehensive PNG, MNG, and JNG file validation library
    in pure Ruby. It validates file structure, chunk validity, CRC checksums,
    zlib compression, and profile conformance. Built with a layered architecture
    using BinData for binary parsing, Lutaml::Model for domain models, and Thor
    for CLI. Supports PNG baseline, MNG-VLC, MNG-LC, and JNG profiles with
    detailed validation reporting compatible with pngcheck output.
  HEREDOC

  spec.homepage = "https://github.com/eikopixel/eikopixel-png-ruby"
  spec.license = "BSD-3-Clause"
  spec.required_ruby_version = ">= 3.0.0"

  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = "https://github.com/eikopixel/eikopixel-png-ruby"
  spec.metadata["changelog_uri"] =
    "https://github.com/eikopixel/eikopixel-png-ruby/blob/main/CHANGELOG.md"
  spec.metadata["bug_tracker_uri"] =
    "https://github.com/eikopixel/eikopixel-png-ruby/issues"
  spec.metadata["rubygems_mfa_required"] = "true"

  # Specify which files should be added to the gem when it is released.
  # The `git ls-files -z` loads the files in the RubyGem that have been added into git.
  spec.files = Dir.chdir(__dir__) do
    `git ls-files -z`.split("\x0").reject do |f|
      (f == __FILE__) || f.match(%r{\A(?:(?:bin|test|spec|features)/|\.(?:git|travis|circleci)|appveyor)})
    end
  end
  spec.bindir = "exe"
  spec.executables = ["eikopixel-png"]
  spec.require_paths = ["lib"]

  spec.add_dependency "bindata", "~> 3.0.1"
  spec.add_dependency "lens_core"
  spec.add_dependency "lutaml", "~> 0.12.48"
  spec.add_dependency "paint", "~> 2.3"
  spec.add_dependency "thor", "~> 1.4"
  spec.add_dependency "yeptris", "~> 0.6.59"
end
