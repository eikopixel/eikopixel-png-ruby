#!/usr/bin/env ruby
# frozen_string_literal: true

require "ruby-prof"

# Profile just the loading of eikopixel-png
result = RubyProf::Profile.profile do
  require_relative "../lib/eikopixel-png"
end

printer = RubyProf::FlatPrinter.new(result)
printer.print($stdout, min_percent: 2)
