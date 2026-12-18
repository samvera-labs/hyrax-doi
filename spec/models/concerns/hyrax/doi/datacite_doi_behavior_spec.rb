# frozen_string_literal: true
require 'rails_helper'
require 'hyrax/doi/spec/shared_specs'

RSpec.describe Hyrax::DOI::DataCiteDOIBehavior do
  it 'names datacite as the registrar of a work type that defines doi' do
    expect(DOIWork.new.doi_registrar).to eq 'datacite'
  end

  it 'names no registrar for a work type without doi' do
    stub_const('NoDOITestWork', Class.new(Hyrax::Work) { def self.name = 'NoDOITestWork' })

    expect(NoDOITestWork.new.doi_registrar).to be_nil
  end

  it 'declares no doi_requested_state of its own' do
    stub_const('NoDOITestWork', Class.new(Hyrax::Work) { def self.name = 'NoDOITestWork' })

    expect(NoDOITestWork.new).not_to respond_to(:doi_requested_state)
  end

  describe 'the examples an adopter runs against their own work type' do
    let(:work) { DOIWork.new }

    it_behaves_like 'a DOI-enabled model'
  end
end
