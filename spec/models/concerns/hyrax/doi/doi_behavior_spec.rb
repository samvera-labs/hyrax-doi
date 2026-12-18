# frozen_string_literal: true
require 'rails_helper'

RSpec.describe Hyrax::DOI::DOIBehavior do
  context 'on a work type that defines doi' do
    before do
      stub_const('DOIBehaviorTestWork', Class.new(Hyrax::Work) do
        def self.name = 'DOIBehaviorTestWork'
        attribute :doi, Valkyrie::Types::Array.of(Valkyrie::Types::String)
      end)
    end

    let(:work) { DOIBehaviorTestWork.new }

    it 'takes part in DOIs' do
      expect(work).to be_doi_enabled
    end

    it 'reads and writes the DOI through doi_value' do
      work.doi_value = ['10.5072/a', '10.5072/b']

      expect(work.doi).to eq ['10.5072/a', '10.5072/b']
      expect(work.doi_value).to eq ['10.5072/a', '10.5072/b']
    end

    it 'recognizes only DOIs among the values held' do
      work.doi = ['not a doi', 'https://doi.org/10.5072/abc']

      expect(work.held_dois).to eq ['10.5072/abc']
    end
  end

  context 'on a work type without doi' do
    before do
      stub_const('PlainTestWork', Class.new(Hyrax::Work) do
        def self.name = 'PlainTestWork'
      end)
    end

    let(:work) { PlainTestWork.new }

    it 'declares no doi of its own' do
      expect(work).not_to respond_to(:doi)
    end

    it 'takes no part in DOIs' do
      expect(work).not_to be_doi_enabled
      expect(work.doi_value).to eq []
      expect(work.held_dois).to eq []
      expect(work.doi_registrar).to be_nil
    end

    it 'ignores a DOI written to it' do
      expect { work.doi_value = ['10.5072/abc'] }.not_to raise_error
      expect(work.doi_value).to eq []
    end
  end
end
