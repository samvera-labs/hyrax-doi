# frozen_string_literal: true
require 'rails_helper'

# The PersistentIdentifier record is the source of truth; the work attribute is a
# projection of it, kept for indexing, display, and API compatibility. These cover
# reading the record through the work and syncing the projection back.
RSpec.describe 'deriving the work attribute from the PID record' do
  before do
    stub_const('ProjectionWork', Class.new(Hyrax::Work) do
      def self.name = 'ProjectionWork'
      attribute :doi, Valkyrie::Types::Array.of(Valkyrie::Types::String)
      attribute :doi_requested_state, Valkyrie::Types::String
    end)
  end

  let(:work) { ProjectionWork.new(id: 'work-1') }

  describe '#persistent_identifiers' do
    it 'is empty for a work with none' do
      expect(work.persistent_identifiers).to be_empty
    end

    it 'finds the records belonging to this work' do
      mine = Hyrax::DOI::PersistentIdentifier.create!(resource_id: 'work-1', scheme: 'doi',
                                                      provider: 'datacite', value: '10.5072/mine',
                                                      origin: 'minted')
      Hyrax::DOI::PersistentIdentifier.create!(resource_id: 'other-work', scheme: 'doi',
                                               provider: 'datacite', value: '10.5072/theirs',
                                               origin: 'minted')

      expect(work.persistent_identifiers).to contain_exactly(mine)
    end

    it 'is empty for an unsaved work with no id' do
      expect(ProjectionWork.new.persistent_identifiers).to be_empty
    end
  end

  describe '#doi_record' do
    it 'returns the primary doi-scheme record' do
      record = Hyrax::DOI::PersistentIdentifier.create!(resource_id: 'work-1', scheme: 'doi',
                                                        provider: 'datacite', value: '10.5072/abc',
                                                        origin: 'minted')
      Hyrax::DOI::PersistentIdentifier.create!(resource_id: 'work-1', scheme: 'raid',
                                               provider: 'datacite', value: '10.5072/raid',
                                               origin: 'minted')

      expect(work.doi_record).to eq record
    end

    it 'is nil when the work has no doi' do
      expect(work.doi_record).to be_nil
    end
  end

  describe '#doi_state' do
    it 'reports what the provider last told us, not the work intent' do
      work.doi_requested_state = 'findable'
      Hyrax::DOI::PersistentIdentifier.create!(resource_id: 'work-1', scheme: 'doi',
                                               provider: 'datacite', value: '10.5072/abc',
                                               origin: 'minted', state: 'registered')

      expect(work.doi_requested_state).to eq 'findable'
      expect(work.doi_state).to eq 'registered'
    end

    it 'is nil without a record' do
      expect(work.doi_state).to be_nil
    end
  end
end
