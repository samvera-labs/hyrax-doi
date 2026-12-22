# frozen_string_literal: true
require 'rails_helper'

RSpec.describe Hyrax::DOI::DOIName do
  describe '.parse' do
    it 'reads a bare DOI, a doi: name and a resolver link as the same DOI' do
      expect(['10.5072/abc', 'doi:10.5072/abc', 'https://www.doi.org/10.5072/abc'].map { |value| described_class.parse(value) })
        .to all(eq '10.5072/abc')
    end

    it 'decodes the escapes in a resolver link' do
      expect(described_class.parse('https://doi.org/10.5072/a%23b%3Fc')).to eq '10.5072/a#b?c'
    end

    it 'keeps a plus sign in a resolver link rather than reading it as a space' do
      expect(described_class.parse('https://doi.org/10.5072/a+b')).to eq '10.5072/a+b'
    end

    it 'keeps a percent sign in a bare DOI' do
      expect(described_class.parse('10.5072/a%23b')).to eq '10.5072/a%23b'
    end

    it 'ends a resolver link at a fragment or query, as a URL does' do
      expect(described_class.parse('https://doi.org/10.5072/abc#section')).to eq '10.5072/abc'
      expect(described_class.parse('https://doi.org/10.5072/a%23b?x=1')).to eq '10.5072/a#b'
    end

    it 'keeps a # or ? in a bare DOI' do
      expect(described_class.parse('10.5072/a#b?c')).to eq '10.5072/a#b?c'
    end

    it 'is nil for a resolver link with a malformed escape' do
      expect(described_class.parse('https://doi.org/10.5072/bad%')).to be_nil
    end

    it 'is nil for a resolver link whose escapes are not valid text' do
      expect(described_class.parse('https://doi.org/10.5072/a%FF')).to be_nil
    end

    it 'is nil for a value that is not a DOI' do
      expect(described_class.parse('not a doi')).to be_nil
    end
  end
end
