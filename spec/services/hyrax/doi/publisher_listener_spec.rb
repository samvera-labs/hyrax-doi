# frozen_string_literal: true
require 'rails_helper'

RSpec.describe Hyrax::DOI::PublisherListener do
  subject(:listener) { described_class.new }

  let(:work) { Hyrax.persister.save(resource: DOIWork.new(title: ['Synced'])) }

  before do
    allow(Hyrax::DOI::SyncDOIJob).to receive(:perform_later)
  end

  # Proves the engine's subscription, not just the listener: a correct listener that was
  # never subscribed would pass every example below.
  describe 'subscription' do
    it 'reacts to an event published through Hyrax' do
      Hyrax::DOI::PersistentIdentifier.create!(resource_id: work.id.to_s,
                                               resource_type: work.class.name,
                                               scheme: 'doi', provider: 'datacite',
                                               value: '10.5072/subscribed', state: 'registered',
                                               origin: 'minted', primary: true)

      Hyrax.publisher.publish('object.metadata.updated', object: work, user: nil)

      expect(Hyrax::DOI::SyncDOIJob).to have_received(:perform_later).with(work.id.to_s)
    end
  end

  describe '#on_object_metadata_updated' do
    context 'for a work type without doi' do
      let(:plain) { valkyrie_create(:hyrax_work, title: ['Plain']) }

      it 'does nothing, even for a recorded DOI' do
        Hyrax::DOI::PersistentIdentifier.create!(resource_id: plain.id.to_s, resource_type: plain.class.name,
                                                 scheme: 'doi', provider: 'datacite', value: '10.5072/plain',
                                                 state: 'registered', origin: 'minted', primary: true)
        allow(Hyrax::DOI::PersistentIdentifier).to receive(:claim_for).and_call_original

        listener.on_object_metadata_updated(object: plain)

        expect(Hyrax::DOI::PersistentIdentifier).not_to have_received(:claim_for)
        expect(Hyrax::DOI::SyncDOIJob).not_to have_received(:perform_later)
      end
    end

    context 'when the work already has a DOI' do
      before do
        Hyrax::DOI::PersistentIdentifier.create!(resource_id: work.id.to_s,
                                                 resource_type: work.class.name,
                                                 scheme: 'doi', provider: 'datacite',
                                                 value: '10.5072/synced', state: 'registered',
                                                 origin: 'minted', primary: true)
      end

      it 'enqueues a sync' do
        listener.on_object_metadata_updated(object: work)

        expect(Hyrax::DOI::SyncDOIJob).to have_received(:perform_later).with(work.id.to_s)
      end
    end

    context 'when the work has no DOI and asked for none' do
      let(:work) { Hyrax.persister.save(resource: DOIWork.new(title: ['Wants none'], doi_requested_state: nil)) }

      it 'does nothing, so editing a work never mints one by accident' do
        listener.on_object_metadata_updated(object: work)

        expect(Hyrax::DOI::SyncDOIJob).not_to have_received(:perform_later)
      end
    end

    context 'when the work asked for a DOI it does not have yet' do
      let(:work) do
        Hyrax.persister.save(
          resource: DOIWork.new(title: ['Wants one'], doi_requested_state: 'draft')
        )
      end

      it 'enqueues a sync so the DOI is minted' do
        listener.on_object_metadata_updated(object: work)

        expect(Hyrax::DOI::SyncDOIJob).to have_received(:perform_later).with(work.id.to_s)
      end

      it 'does nothing when the policy excludes the work type' do
        Hyrax::DOI.configure do |config|
          config.minting_policy = Hyrax::DOI::MintingPolicy.new(work_types: ['SomethingElse'])
        end

        listener.on_object_metadata_updated(object: work)

        expect(Hyrax::DOI::SyncDOIJob).not_to have_received(:perform_later)
      end
    end

    context 'when the work saved with a DOI reserved before it existed' do
      let(:work) do
        Hyrax.persister.save(resource: DOIWork.new(title: ['Reserved'], depositor: 'owner', doi: ['10.5072/reserved']))
      end

      before do
        Hyrax::DOI::PersistentIdentifier.create!(resource_id: nil, resource_type: nil,
                                                 scheme: 'doi', provider: 'datacite',
                                                 value: '10.5072/reserved', state: 'draft',
                                                 reserved_by: 'owner', origin: 'minted', primary: true)
      end

      it 'claims the reservation for the work' do
        listener.on_object_metadata_updated(object: work)

        record = Hyrax::DOI::PersistentIdentifier.find_by(value: '10.5072/reserved')
        expect(record.resource_id).to eq work.id.to_s
        expect(record.resource_type).to eq work.class.name
      end

      it 'enqueues a sync, so DataCite gets the work-s metadata' do
        listener.on_object_metadata_updated(object: work)

        expect(Hyrax::DOI::SyncDOIJob).to have_received(:perform_later).with(work.id.to_s)
      end

      it 'keeps the reservation for its owner when someone else enters the DOI first' do
        theirs = Hyrax.persister.save(
          resource: DOIWork.new(title: ['Taken'], depositor: 'someone-else', doi: ['10.5072/reserved'])
        )

        listener.on_object_metadata_updated(object: theirs)
        expect(Hyrax::DOI::SyncDOIJob).not_to have_received(:perform_later)

        listener.on_object_metadata_updated(object: work)
        expect(work.doi_record).to have_attributes(resource_id: work.id.to_s, origin: 'minted')
      end

      it 'does not claim a reservation for a work holding a different DOI' do
        other = Hyrax.persister.save(
          resource: DOIWork.new(title: ['Unrelated'], doi: ['10.5072/unrelated'])
        )

        listener.on_object_metadata_updated(object: other)

        expect(Hyrax::DOI::PersistentIdentifier.find_by(value: '10.5072/reserved').resource_id)
          .to be_nil
      end
    end

    context 'when the work saved with a DOI we have no record of' do
      let(:doi) { '10.9999/theirs' }
      let(:work) { Hyrax.persister.save(resource: DOIWork.new(title: ['Published'], doi: [doi])) }
      let(:record) { Hyrax::DOI::PersistentIdentifier.find_by(value: doi) }

      it 'records it as issued elsewhere, and sends nothing' do
        listener.on_object_metadata_updated(object: work)

        expect(record).to have_attributes(origin: 'external', resource_id: work.id.to_s)
        expect(Hyrax::DOI::SyncDOIJob).not_to have_received(:perform_later)
      end

      it 'stops syncing the DOI it replaced' do
        Hyrax::DOI::PersistentIdentifier.create!(resource_id: work.id.to_s, resource_type: 'DOIWork',
                                                 scheme: 'doi', provider: 'datacite',
                                                 value: '10.5072/earlier', state: 'draft',
                                                 origin: 'minted', primary: true)

        listener.on_object_metadata_updated(object: work)

        expect(work.doi_record).to eq record
        expect(work.doi_state).to be_nil
        expect(Hyrax::DOI::SyncDOIJob).not_to have_received(:perform_later)
      end

      it 'leaves the record alone when another work already holds that DOI' do
        theirs = Hyrax::DOI::PersistentIdentifier.create!(resource_id: 'another-work', resource_type: 'DOIWork',
                                                          scheme: 'doi', provider: 'datacite', value: doi,
                                                          state: 'findable', origin: 'minted', primary: true)

        listener.on_object_metadata_updated(object: work)

        expect(theirs.reload).to have_attributes(resource_id: 'another-work', origin: 'minted')
        expect(Hyrax::DOI::SyncDOIJob).not_to have_received(:perform_later)
      end

      it 'does not fail the save when another work records that DOI at the same moment' do
        recorder = instance_double(Hyrax::DOI::IdentifierRecorder)
        allow(recorder).to receive(:record_external).and_raise(Hyrax::DOI::IdentifierRecorder::Conflict)
        allow(Hyrax::DOI::IdentifierRecorder).to receive(:new).and_return(recorder)

        expect { listener.on_object_metadata_updated(object: work) }.not_to raise_error
        expect(Hyrax::DOI::SyncDOIJob).not_to have_received(:perform_later)
      end

      it 'records a DOI entered as a link under its plain form' do
        linked = Hyrax.persister.save(resource: DOIWork.new(title: ['Linked'], doi: ['https://doi.org/10.9999/linked']))
        listener.on_object_metadata_updated(object: linked)

        expect(linked.doi_record).to have_attributes(value: '10.9999/linked', origin: 'external')
      end

      it 'leaves values that are not DOIs alone' do
        work.doi = [doi, 'ISBN 123']
        listener.on_object_metadata_updated(object: work)

        expect(work.doi).to eq [doi, 'ISBN 123']
      end

      it 'does not fail the save when no provider is configured' do
        Hyrax::DOI.configure { |config| config.default_providers = {} }

        expect { listener.on_object_metadata_updated(object: work) }
          .not_to change(Hyrax::DOI::PersistentIdentifier, :count)
        expect(Hyrax::DOI::SyncDOIJob).not_to have_received(:perform_later)
      end

      context 'when doi holds a value that is not a DOI' do
        let(:doi) { 'local-accession-42' }

        it 'records nothing for a value that is not a DOI' do
          listener.on_object_metadata_updated(object: work)

          expect(Hyrax::DOI::PersistentIdentifier.for_resource(work.id.to_s)).to be_empty
        end
      end
    end

    context 'when the DOI came from somewhere else' do
      before do
        Hyrax::DOI::PersistentIdentifier.create!(resource_id: work.id.to_s,
                                                 resource_type: work.class.name,
                                                 scheme: 'doi', provider: 'external',
                                                 value: '10.9999/theirs', state: nil,
                                                 origin: 'external', primary: true)
      end

      it 'leaves it alone rather than pushing metadata for an identifier we do not own' do
        listener.on_object_metadata_updated(object: work)

        expect(Hyrax::DOI::SyncDOIJob).not_to have_received(:perform_later)
      end
    end
  end

  describe '#on_object_acl_updated' do
    let(:acl) { instance_double(Hyrax::AccessControlList, resource: work) }

    before do
      Hyrax::DOI::PersistentIdentifier.create!(resource_id: work.id.to_s,
                                               resource_type: work.class.name,
                                               scheme: 'doi', provider: 'datacite',
                                               value: '10.5072/embargoed', state: 'registered',
                                               origin: 'minted', primary: true)
    end

    it 'enqueues a sync when permissions change' do
      listener.on_object_acl_updated(acl:, result: :success)

      expect(Hyrax::DOI::SyncDOIJob).to have_received(:perform_later).with(work.id.to_s)
    end

    it 'ignores a failed ACL save' do
      listener.on_object_acl_updated(acl:, result: :failure)

      expect(Hyrax::DOI::SyncDOIJob).not_to have_received(:perform_later)
    end
  end
end
