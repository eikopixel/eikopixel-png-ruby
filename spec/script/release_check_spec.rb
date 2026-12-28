# frozen_string_literal: true

require "spec_helper"
require "fileutils"
require "tmpdir"
require_relative "../../script/release_check"

RSpec.describe ReleaseCheck do
  let(:tmpdir) { Dir.mktmpdir }
  let(:lockfile) { File.join(tmpdir, "Gemfile.lock") }
  let(:clean) do
    "PATH\n  remote: .\n  specs:\n    eikopixel-png (0.2.3)\n      bindata\n"
  end

  after { FileUtils.remove_entry(tmpdir) }

  it "accepts a lockfile whose PATH gem carries the version" do
    File.write(lockfile, clean)

    expect(described_class.violations(version: "0.2.3", lockfile: lockfile))
      .to eq([])
  end

  it "reports a lockfile that lags the version" do
    File.write(lockfile, clean)

    violations = described_class.violations(version: "0.2.4",
                                            lockfile: lockfile)

    expect(violations.size).to eq(1)
    expect(violations.first).to include("0.2.3", "0.2.4", "release:prepare")
  end

  it "reports a lockfile without the PATH gem version" do
    File.write(lockfile, "PATH\n  remote: .\n  specs:\n")

    expect(described_class.violations(version: "0.2.3", lockfile: lockfile))
      .to include(a_string_matching(/unversioned/))
  end

  it "ignores a missing lockfile" do
    expect(described_class.violations(version: "0.2.3", lockfile: lockfile))
      .to eq([])
  end
end
