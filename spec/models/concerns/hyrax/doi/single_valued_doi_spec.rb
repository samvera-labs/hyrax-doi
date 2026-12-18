# frozen_string_literal: true
require 'rails_helper'

RSpec.describe 'a work type whose doi holds one value' do
  # Recording a DOI always writes an array. Valkyrie::Types::String quietly accepts one, but
  # Strict::String raises Dry::Types::ConstraintError, which would fail every sync.
  it 'is written the first DOI rather than an array it would reject' do
    stub_const('StrictDOIWork', Class.new(Hyrax::Work) do
      def self.name = 'StrictDOIWork'
      attribute :doi, Valkyrie::Types::Strict::String
    end)

    work = StrictDOIWork.new
    expect { work.doi_value = ['10.5072/abc'] }.not_to raise_error
    expect(work.doi).to eq '10.5072/abc'
    expect(work.doi_value).to eq ['10.5072/abc']
  end
end
