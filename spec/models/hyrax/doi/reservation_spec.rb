# frozen_string_literal: true
require 'rails_helper'

RSpec.describe Hyrax::DOI::PersistentIdentifier, '.claim_for' do
  let(:work) { DOIWork.new(id: 'work-1', depositor: 'depositor', doi: ['10.5072/reserved']) }

  def reserve(by: nil, for_work: nil)
    described_class.create!(scheme: 'doi', provider: 'datacite', value: '10.5072/reserved', state: 'draft',
                            origin: 'minted', reserved_by: by, reserved_for: for_work)
  end

  it 'gives a new deposit the DOI its depositor reserved' do
    reserve(by: 'depositor')
    expect(described_class.claim_for(work)&.resource_id).to eq 'work-1'
  end

  it 'keeps a reservation with the work that claimed it, when a second save read it first' do
    reservation = reserve(by: 'depositor')
    second = DOIWork.new(id: 'work-2', depositor: 'depositor', doi: ['10.5072/reserved'])
    described_class.claim_for(work)
    allow(described_class).to receive(:reserved_for_use_by).and_return(described_class.where(id: reservation.id))

    described_class.claim_for(second)

    expect(reservation.reload.resource_id).to eq 'work-1'
  end

  it 'gives a work its reserved DOI however the DOI is capitalized' do
    reserve(by: 'depositor')
    work.doi = ['10.5072/RESERVED']

    expect(described_class.claim_for(work)&.resource_id).to eq 'work-1'
  end

  it 'gives a work the DOI a manager reserved while editing it' do
    reserve(by: 'manager', for_work: 'work-1')
    expect(described_class.claim_for(work)&.resource_id).to eq 'work-1'
  end

  {
    'someone else reserved' => { by: 'someone-else' },
    'its depositor reserved for another work' => { by: 'depositor', for_work: 'work-2' },
    'nobody is recorded as reserving' => {}
  }.each do |description, reservation|
    it "does not give a work a DOI #{description}" do
      record = reserve(**reservation)

      expect(described_class.claim_for(work)).to be_nil
      expect(record.reload.resource_id).to be_nil
    end
  end

  it 'does not match a work with no depositor to a reservation with no owner' do
    reserve
    work.depositor = nil

    expect(described_class.claim_for(work)).to be_nil
  end
end
