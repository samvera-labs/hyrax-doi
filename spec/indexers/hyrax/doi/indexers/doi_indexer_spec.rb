# frozen_string_literal: true
require 'rails_helper'

RSpec.describe Hyrax::DOI::Indexers::DOIIndexer do
  before do
    stub_const('IndexedDOIWork', Class.new(Hyrax::Work) do
      def self.name = 'IndexedDOIWork'
      attribute :doi, Valkyrie::Types::Array.of(Valkyrie::Types::String)
      attribute :doi_requested_state, Valkyrie::Types::String
    end)

    stub_const('IndexedDOIWorkIndexer', Class.new(Hyrax::Indexers::PcdmObjectIndexer(IndexedDOIWork)) do
      include Hyrax::DOI::Indexers::DOIIndexer
    end)
  end

  let(:work) { IndexedDOIWork.new(id: 'indexed-1') }
  let(:document) { IndexedDOIWorkIndexer.new(resource: work).to_solr }

  it 'indexes the doi' do
    work.doi_value = ['10.5072/abc']
    expect(document['doi_ssim']).to eq ['10.5072/abc']
    expect(document['doi_tesim']).to eq ['10.5072/abc']
  end

  it 'indexes the intent and the provider state separately' do
    work.doi_requested_state = 'findable'
    Hyrax::DOI::PersistentIdentifier.create!(resource_id: 'indexed-1', scheme: 'doi',
                                             provider: 'datacite', value: '10.5072/abc',
                                             origin: 'minted', state: 'registered')

    expect(document['doi_requested_state_ssi']).to eq 'findable'
    expect(document['doi_state_ssi']).to eq 'registered'
  end

  it 'emits empty values rather than failing for a work with no DOI yet' do
    expect(document['doi_ssim']).to eq []
    expect(document['doi_state_ssi']).to be_nil
  end

  it 'indexes only the values that are DOIs' do
    work.doi_value = ['978-3-16-148410-0', '10.5072/abc']

    expect(document['doi_ssim']).to eq ['10.5072/abc']
    expect(document['doi_tesim']).to eq ['10.5072/abc']
  end

  it 'indexes the state of a reserved DOI that is not attached to the work yet' do
    work.doi_value = ['10.5072/abc']
    Hyrax::DOI::PersistentIdentifier.create!(scheme: 'doi', provider: 'datacite', value: '10.5072/abc',
                                             origin: 'minted', state: 'draft')

    expect(document['doi_state_ssi']).to eq 'draft'
  end

  it 'does not index the state of a DOI another work holds' do
    work.doi_value = ['10.5072/abc']
    Hyrax::DOI::PersistentIdentifier.create!(resource_id: 'someone-else', scheme: 'doi', provider: 'datacite',
                                             value: '10.5072/abc', origin: 'minted', state: 'findable')

    expect(document['doi_state_ssi']).to be_nil
  end

  describe 'with no setup in the application' do
    before do
      stub_const('UnwiredDOIWork', Class.new(IndexedDOIWork) { def self.name = 'UnwiredDOIWork' })
    end

    let(:unwired) { UnwiredDOIWork.new(id: 'unwired-1', doi: ['10.5072/abc']) }

    it 'indexes the doi through the indexer the work type defines' do
      stub_const('UnwiredDOIWorkIndexer', Class.new(Hyrax::Indexers::PcdmObjectIndexer(UnwiredDOIWork)))

      expect(Hyrax::Indexers::ResourceIndexer.for(resource: unwired).to_solr['doi_ssim']).to eq ['10.5072/abc']
    end

    it 'indexes the doi through the indexer Hyrax generates' do
      expect(Hyrax::Indexers::ResourceIndexer.for(resource: unwired).to_solr['doi_ssim']).to eq ['10.5072/abc']
    end
  end

  it 'adds no DOI fields for a work type without doi' do
    plain = Class.new(Hyrax::Work) { def self.name = 'PlainWork' }
    indexer = Class.new(Hyrax::Indexers::PcdmObjectIndexer(plain)) do
      include Hyrax::DOI::Indexers::DOIIndexer
    end

    expect(indexer.new(resource: plain.new).to_solr.keys)
      .not_to include('doi_ssim', 'doi_tesim', 'doi_state_ssi', 'doi_requested_state_ssi')
  end
  describe 'a work type whose schema also indexes doi' do
    before do
      stub_const('SchemaDOIWork', Class.new(Hyrax::Work) { include Hyrax::Schema(:doi) })
      stub_const('SchemaDOIWorkIndexer', Class.new(Hyrax::Indexers::PcdmObjectIndexer(SchemaDOIWork)) do
        include Hyrax::Indexer(:doi)
      end)
    end

    it 'indexes the DOIs rather than the text the property holds' do
      work = SchemaDOIWork.new(id: 'schema-1', doi: ['https://doi.org/10.5072/ABC', 'not a doi'])
      document = Hyrax::Indexers::ResourceIndexer.for(resource: work).to_solr

      expect(document['doi_ssim']).to eq ['10.5072/ABC']
      expect(document['doi_tesim']).to eq ['10.5072/ABC']
    end
  end
end
