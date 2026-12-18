# frozen_string_literal: true
require 'rails_helper'

RSpec.describe Hyrax::DOI::IdentifierRecorder do
  let(:work) { DOIWork.new(id: 'work-1', title: ['Moomin'], depositor: 'owner') }

  describe '#record_minted' do
    it 'creates a row we may update at the provider' do
      recorder = described_class.new(scheme: 'doi', provider: 'datacite')
      record = recorder.record_minted(resource: work, value: '10.5072/minted', state: 'draft')

      expect(record).to be_persisted
      expect(record.origin).to eq Hyrax::DOI::PersistentIdentifier::MINTED
      expect(record.state).to eq 'draft'
      expect(record.resource_id).to eq 'work-1'
      expect(record.resource_type).to eq 'DOIWork'
    end

    it 'makes the DOI reachable through the work' do
      described_class.new(scheme: 'doi', provider: 'datacite')
                     .record_minted(resource: work, value: '10.5072/minted', state: 'registered')

      expect(work.doi_record&.value).to eq '10.5072/minted'
      expect(work.doi_state).to eq 'registered'
    end

    it 'updates the row rather than adding a second one for the same identifier' do
      recorder = described_class.new(scheme: 'doi', provider: 'datacite')
      recorder.record_minted(resource: work, value: '10.5072/same', state: 'draft')
      recorder.record_minted(resource: work, value: '10.5072/same', state: 'findable')

      expect(Hyrax::DOI::PersistentIdentifier.for_resource('work-1').count).to eq 1
      expect(work.doi_state).to eq 'findable'
    end
  end

  describe '#record_external' do
    it 'marks a DOI someone else minted so it is never updated at the provider' do
      record = described_class.new(scheme: 'doi', provider: 'datacite')
                              .record_external(resource: work, value: '10.5072/theirs')

      expect(record.origin).to eq Hyrax::DOI::PersistentIdentifier::EXTERNAL
      expect(record).not_to be_minted
      expect(record.state).to be_nil
    end
  end

  describe 'an identifier already recorded' do
    let(:recorder) { described_class.new(scheme: 'doi', provider: 'datacite') }
    let(:other_work) { DOIWork.new(id: 'work-2', title: ['Snufkin']) }

    def stored(value)
      records = Hyrax::DOI::PersistentIdentifier.with_value(value)
      expect(records.count).to eq 1
      records.first!
    end

    it 'is not moved to another work' do
      recorder.record_minted(resource: work, value: '10.5072/taken', state: 'findable')

      expect { recorder.record_minted(resource: other_work, value: '10.5072/taken') }
        .to raise_error(described_class::Conflict)
      expect(stored('10.5072/taken').resource_id).to eq 'work-1'
    end

    it 'keeps being minted here when recorded again as external' do
      recorder.record_minted(resource: work, value: '10.5072/ours', state: 'findable')

      expect { recorder.record_external(resource: work, value: '10.5072/ours') }.to raise_error(described_class::Conflict)
      expect(stored('10.5072/ours')).to be_minted
    end

    it 'keeps being external when recorded again as minted' do
      recorder.record_external(resource: work, value: '10.5072/theirs')

      expect { recorder.record_minted(resource: work, value: '10.5072/theirs') }.to raise_error(described_class::Conflict)
      expect(stored('10.5072/theirs')).to be_external
    end

    it 'is not recorded under the doi scheme when it is not a DOI' do
      expect { recorder.record_external(resource: work, value: 'not a doi') }.to raise_error(ArgumentError)
      expect(Hyrax::DOI::PersistentIdentifier.count).to eq 0
    end

    it 'is reused when another save records it between looking and inserting' do
      recorder.record_external(resource: work, value: '10.5072/raced')
      lookups = 0
      allow(recorder).to receive(:locked_row).and_wrap_original do |original, *args|
        (lookups += 1) == 1 ? nil : original.call(*args)
      end

      record = recorder.record_external(resource: work, value: '10.5072/raced')

      expect(record).to eq stored('10.5072/raced')
    end

    it 'is the same identifier whether written with doi: or bare' do
      record = recorder.record_external(resource: work, value: 'doi:10.5072/Prefixed')
      recorder.record_external(resource: work, value: '10.5072/prefixed')

      expect(record.value).to eq '10.5072/Prefixed'
      expect(stored('10.5072/prefixed')).to eq record
      expect(work.doi_record).to eq record
    end
  end

  # Hyrax's spec helper runs every thread on the example's one connection, inside a
  # transaction, so two works cannot race here. A connection outside Rails shows instead that
  # the row stays locked while the recorder decides, which is what makes a second work wait
  # and then find it taken.
  describe 'recording a reservation for a work' do
    let(:value) { '10.5072/contested' }
    let(:table) { Hyrax::DOI::PersistentIdentifier.table_name }

    def outside_connection
      config = ActiveRecord::Base.connection_db_config.configuration_hash
      PG.connect(host: config[:host], port: config[:port], user: config[:username],
                 password: config[:password], dbname: config[:database])
    end

    def outside_can_lock_row?
      connection = outside_connection
      connection.exec('BEGIN')
      connection.exec_params("SELECT id FROM #{table} WHERE value = $1 FOR UPDATE NOWAIT", [value])
      true
    rescue PG::LockNotAvailable
      false
    ensure
      connection&.exec('ROLLBACK')
      connection&.close
    end

    before do
      connection = outside_connection
      connection.exec_params(<<~SQL.squish, [value])
        INSERT INTO #{table} (scheme, provider, value, origin, state, "primary", reserved_by, created_at, updated_at)
        VALUES ('doi', 'datacite', $1, 'minted', 'draft', true, 'owner', now(), now())
      SQL
      connection.close
    end

    after(:context) do
      connection = outside_connection
      connection.exec_params("DELETE FROM #{Hyrax::DOI::PersistentIdentifier.table_name} WHERE value = $1",
                             ['10.5072/contested'])
      connection.close
    end

    it 'locks the row while it checks who holds it' do
      recorder = described_class.new(scheme: 'doi', provider: 'datacite')
      lockable_while_checking = nil
      allow(recorder).to receive(:refuse_conflict).and_wrap_original do |original, *args, **kwargs|
        lockable_while_checking = outside_can_lock_row?
        original.call(*args, **kwargs)
      end

      recorder.record_minted(resource: work, value:, state: 'draft')

      expect(lockable_while_checking).to be false
    end
  end

  # A draft reserved from the deposit form exists before the work does, so it cannot carry a
  # resource_id yet. Without this the DOI is an orphan at DataCite with no local trace.
  describe '#record_reservation' do
    it 'records a draft that has no work yet' do
      record = described_class.new(scheme: 'doi', provider: 'datacite')
                              .record_reservation(value: '10.5072/reserved', reserved_by: 'owner', reserved_for: 'work-9')

      expect(record).to have_attributes(resource_id: nil, reserved_by: 'owner', reserved_for: 'work-9')
      expect(record.state).to eq 'draft'
      expect(Hyrax::DOI::PersistentIdentifier.unattached).to include(record)
    end

    it 'attaches the reservation to the work that ends up using it' do
      recorder = described_class.new(scheme: 'doi', provider: 'datacite')
      recorder.record_reservation(value: '10.5072/reserved', reserved_by: 'owner')
      recorder.record_minted(resource: work, value: '10.5072/reserved', state: 'draft')

      expect(Hyrax::DOI::PersistentIdentifier.where(value: '10.5072/reserved').count).to eq 1
      expect(work.doi_record&.resource_id).to eq 'work-1'
    end

    it 'refuses to record a reservation again, which would hand it to someone else' do
      recorder = described_class.new(scheme: 'doi', provider: 'datacite')
      recorder.record_reservation(value: '10.5072/reserved', reserved_by: 'owner')

      expect { recorder.record_reservation(value: '10.5072/reserved', reserved_by: 'someone-else', reserved_for: 'work-9') }
        .to raise_error(described_class::Conflict)
      expect(Hyrax::DOI::PersistentIdentifier.with_value('10.5072/reserved').first)
        .to have_attributes(reserved_by: 'owner', reserved_for: nil)
    end

    it 'leaves a reservation someone else made for its owner' do
      recorder = described_class.new(scheme: 'doi', provider: 'datacite')
      recorder.record_reservation(value: '10.5072/reserved', reserved_by: 'someone-else')

      expect { recorder.record_minted(resource: work, value: '10.5072/reserved', state: 'draft') }
        .to raise_error(described_class::Conflict)
      expect(Hyrax::DOI::PersistentIdentifier.unattached.with_value('10.5072/reserved')).to exist
    end

    it 'leaves a reservation made for another work for that work' do
      recorder = described_class.new(scheme: 'doi', provider: 'datacite')
      recorder.record_reservation(value: '10.5072/reserved', reserved_by: 'owner', reserved_for: 'work-9')

      expect { recorder.record_minted(resource: work, value: '10.5072/reserved', state: 'draft') }
        .to raise_error(described_class::Conflict)
      expect(Hyrax::DOI::PersistentIdentifier.unattached.with_value('10.5072/reserved')).to exist
    end
  end
end
