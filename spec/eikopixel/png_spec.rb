# frozen_string_literal: true

RSpec.describe Eikopixel::Png do
  it "has a version number" do
    expect(Eikopixel::Png::VERSION).not_to be_nil
  end

  it "defines the main module" do
    expect(described_class).to be_a(Module)
  end

  it "defines Error classes" do
    expect(Eikopixel::Png::Error).to be < StandardError
    expect(Eikopixel::Png::ValidationError).to be < Eikopixel::Png::Error
    expect(Eikopixel::Png::ParseError).to be < Eikopixel::Png::Error
  end
end
