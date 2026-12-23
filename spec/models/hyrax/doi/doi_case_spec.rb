# frozen_string_literal: true
require 'rails_helper'

RSpec.describe 'DOIs written in a different case' do
  let(:work) { DOIWork.new(id: 'work-1', depositor: 'depositor', doi: ['10.5072/ABC-DEF']) }
  let(:recorder) { Hyrax::DOI::IdentifierRecorder.new(scheme: 'doi', provider: 'datacite') }

  before do
    Hyrax::DOI::PersistentIdentifier.create!(scheme: 'doi', provider: 'datacite', value: '10.5072/abc-def',
                                             origin: 'minted', state: 'findable', resource_id: 'work-1')
  end

  it 'are the same DOI to the record a work holds' do
    expect(Hyrax::DOI::PersistentIdentifier.held_by(work)&.value).to eq '10.5072/abc-def'
  end

  it 'are recorded once' do
    expect { recorder.record_minted(resource: work, value: '10.5072/ABC-DEF', state: 'findable') }
      .not_to change(Hyrax::DOI::PersistentIdentifier, :count)
  end

  it 'are refused as a duplicate' do
    duplicate = Hyrax::DOI::PersistentIdentifier.new(scheme: 'doi', provider: 'datacite', value: '10.5072/ABC-DEF',
                                                     origin: 'external')
    expect(duplicate).not_to be_valid
  end

  it 'give the work the state its DOI was recorded with' do
    expect(work.doi_state).to eq 'findable'
  end
end
