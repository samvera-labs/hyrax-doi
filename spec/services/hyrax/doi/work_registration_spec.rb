# frozen_string_literal: true
require 'rails_helper'

RSpec.describe Hyrax::DOI::WorkRegistration do
  subject(:registration) { described_class.new(work.id.to_s) }

  let(:base) { 'https://api.test.datacite.org' }
  let(:work) { Hyrax.persister.save(resource: DOIWork.new(title: ['Wants one'], doi_requested_state: 'draft')) }
  let(:records) { Hyrax::DOI::PersistentIdentifier.for_resource(work.id.to_s) }

  before do
    store = Class.new(Hyrax::DOI::CredentialStore) do
      def fetch(provider:)
        Hyrax::DOI::Credentials.new(provider:, prefix: '10.5072', username: 'u', password: 'p', mode: 'test')
      end
    end
    Hyrax::DOI.configure { |config| config.credential_store = store.new }
    allow(Rails.application.routes.url_helpers).to receive(:polymorphic_url)
      .and_return('https://repo.example.edu/works/abc')
    stub_mint
    stub_submit
    stub_request(:get, %r{#{base}/dois/}).to_return(status: 404, body: '{}')
  end

  def stub_mint
    stub_request(:post, "#{base}/dois").to_return(status: 201, body: { data: { id: '10.5072/new' } }.to_json)
  end

  def stub_submit(doi: '10.5072/new', status: 200, body: { data: { id: doi, attributes: { state: 'draft' } } })
    stub_request(:put, "#{base}/dois/#{doi}").to_return(status:, body: body.to_json)
  end

  def record_for(value, origin: 'minted', resource_id: work.id.to_s)
    Hyrax::DOI::PersistentIdentifier.create!(resource_id:, resource_type: 'DOIWork', scheme: 'doi',
                                             provider: 'datacite', value:, state: 'draft', origin:, primary: true)
  end

  def saved_doi
    Hyrax.query_service.find_by(id: work.id).doi_value
  end

  describe 'a first mint' do
    it 'records the DOI and stores it on the work' do
      registration.call

      expect(records.pluck(:value, :state, :origin)).to eq [['10.5072/new', 'draft', 'minted']]
      expect(saved_doi).to eq ['10.5072/new']
    end

    it 'notes when the provider was last updated' do
      freeze_time do
        registration.call
        expect(records.first.last_synced_at).to eq Time.current
      end
    end

    it 'updates the index, so the show page has the DOI' do
      allow(Hyrax.index_adapter).to receive(:save)
      registration.call

      expect(Hyrax.index_adapter).to have_received(:save).with(resource: have_attributes(doi: ['10.5072/new']))
    end
  end

  describe 'a mint whose metadata DataCite then rejects' do
    before { stub_submit(status: 422, body: { errors: [{ source: 'titles', title: 'is invalid' }] }) }

    it 'keeps the DOI that was created, and why it failed' do
      result = registration.call

      expect(result).to be_failure
      expect(records.first).to have_attributes(value: '10.5072/new', last_error: /titles is invalid/)
      expect(saved_doi).to eq ['10.5072/new']
    end

    it 'logs the failure' do
      allow(Hyrax.logger).to receive(:error)
      registration.call

      expect(Hyrax.logger).to have_received(:error).with(/#{work.id}.*titles is invalid/)
    end

    it 'reuses that DOI next time rather than creating another' do
      registration.call
      stub_submit
      described_class.new(work.id.to_s).call

      expect(a_request(:post, "#{base}/dois")).to have_been_made.once
      expect(records.first.last_error).to be_nil
    end
  end

  describe 'a findable DOI hidden while the work is missing required metadata' do
    let(:work) do
      Hyrax.persister.save(resource: DOIWork.new(title: ['Now private'], doi: ['10.5072/shown'],
                                                 doi_requested_state: 'findable'))
    end

    before do
      record_for('10.5072/shown').update!(state: 'findable')
      stub_request(:get, "#{base}/dois/10.5072/shown")
        .to_return(status: 200, body: { data: { id: '10.5072/shown', attributes: { state: 'findable' } } }.to_json)
      stub_submit(doi: '10.5072/shown', body: { data: { id: '10.5072/shown', attributes: { state: 'registered' } } })
    end

    it 'records the state DataCite moved it to, along with the missing fields' do
      result = registration.call

      expect(result).to be_failure
      expect(records.first).to have_attributes(state: 'registered', last_error: /DataCite requires/)
    end
  end

  describe 'a registrar that creates a DOI and fails without reporting it through the block' do
    before do
      silent = instance_double(Hyrax::DOI::DataCiteRegistrar)
      allow(silent).to receive(:register!)
        .and_return(Hyrax::DOI::RegistrationResult.new(identifier: '10.5072/unreported', errors: ['metadata refused']))
      allow(Hyrax::Identifier::Registrar).to receive(:for).and_return(silent)
    end

    it 'keeps the DOI it returned, so the next save does not create another' do
      result = registration.call

      expect(result).to be_failure
      expect(records.pluck(:value, :last_error)).to eq [['10.5072/unreported', 'metadata refused']]
      expect(saved_doi).to eq ['10.5072/unreported']
    end
  end

  it 'reuses a recorded DOI that never reached the work' do
    record_for('10.5072/recorded')
    stub_submit(doi: '10.5072/recorded')

    registration.call

    expect(a_request(:post, "#{base}/dois")).not_to have_been_made
    expect(saved_doi).to eq ['10.5072/recorded']
  end

  it 'does not mint when another process minted while this one waited its turn' do
    stub_submit(doi: '10.5072/theirs')
    allow(Hyrax::DOI::WorkLock).to receive(:hold).with(work.id.to_s) do |&block|
      record_for('10.5072/theirs')
      block.call
    end

    registration.call

    expect(a_request(:post, "#{base}/dois")).not_to have_been_made
    expect(records.pluck(:value)).to eq ['10.5072/theirs']
  end

  it 'keeps edits saved while DataCite was responding' do
    stub_request(:put, "#{base}/dois/10.5072/new").to_return do
      edited = Hyrax.query_service.find_by(id: work.id)
      edited.title = ['Edited meanwhile']
      Hyrax.persister.save(resource: edited)
      { status: 200, body: { data: { id: '10.5072/new', attributes: { state: 'draft' } } }.to_json }
    end

    registration.call

    expect(Hyrax.query_service.find_by(id: work.id)).to have_attributes(title: ['Edited meanwhile'], doi: ['10.5072/new'])
  end

  it 'keeps a DOI the depositor put in place of ours while DataCite was responding' do
    Hyrax.persister.save(resource: work.tap { |w| w.doi = ['10.5072/ours'] })
    record_for('10.5072/ours')
    stub_request(:put, "#{base}/dois/10.5072/ours").to_return do
      edited = Hyrax.query_service.find_by(id: work.id)
      edited.doi = ['10.9999/published']
      Hyrax.persister.save(resource: edited)
      { status: 200, body: { data: { id: '10.5072/ours', attributes: { state: 'draft' } } }.to_json }
    end

    registration.call

    expect(saved_doi).to eq ['10.9999/published']
  end

  it 'waits for a file attachment to finish before saving the DOI' do
    locked = []
    allow_any_instance_of(Hyrax::LockManager).to receive(:lock) do |_manager, key, **, &block|
      locked << key.to_s
      block.call
    end

    registration.call

    expect(locked).to eq [work.id.to_s]
    expect(saved_doi).to eq ['10.5072/new']
  end

  describe 'an attribute that also holds other identifiers' do
    it 'keeps them when minting' do
      Hyrax.persister.save(resource: work.tap { |w| w.doi = ['ISBN 123'] })

      expect(registration.call).to be_success
      expect(saved_doi).to contain_exactly('10.5072/new', 'ISBN 123')
    end

    it 'updates our DOI wherever it is listed, and keeps the rest' do
      Hyrax.persister.save(resource: work.tap { |w| w.doi = ['ISBN 123', '10.5072/ours'] })
      record_for('10.5072/ours')
      stub_submit(doi: '10.5072/ours')

      expect(registration.call).to be_success
      expect(saved_doi).to contain_exactly('ISBN 123', '10.5072/ours')
    end
  end

  describe 'a registrar from another provider' do
    def use_registrar(result)
      registrar = Class.new do
        define_method(:register!) { |object:| result } # rubocop:disable Lint/UnusedBlockArgument
      end
      allow(Hyrax::Identifier::Registrar).to receive(:for).and_return(registrar.new)
    end

    it 'has its DOI recorded even when it does not report a change' do
      use_registrar(Hyrax::DOI::RegistrationResult.new(identifier: '10.7777/other'))
      registration.call

      expect(records.pluck(:value)).to eq ['10.7777/other']
    end

    it 'may return anything with an identifier, which is all Hyrax asks of one' do
      use_registrar(Struct.new(:identifier).new('10.7777/other'))

      expect(registration.call).to be_success
      expect(records.pluck(:value)).to eq ['10.7777/other']
    end
  end

  describe 'a DOI this repository did not mint' do
    let(:work) do
      Hyrax.persister.save(resource: DOIWork.new(title: ['Theirs'], doi: ['10.9999/theirs'], doi_requested_state: 'draft'))
    end

    it 'is refused when it is recorded as external' do
      record_for('10.9999/theirs', origin: 'external')

      expect(registration.call.error_message).to match(/not minted by this repository/)
      expect(a_request(:any, /#{base}/)).not_to have_been_made
    end

    it 'is refused when there is no record of it' do
      expect(registration.call.error_message).to match(/not minted by this repository/)
      expect(a_request(:any, /#{base}/)).not_to have_been_made
    end

    it 'is refused even when the work once held one we minted' do
      record_for('10.5072/earlier')

      expect(registration.call).to be_failure
      expect(a_request(:any, /#{base}/)).not_to have_been_made
    end
  end

  it 'refuses a DOI someone else has reserved, and sends nothing' do
    Hyrax.persister.save(resource: work.tap { |w| w.doi = ['10.5072/reserved'] })
    reservation = record_for('10.5072/reserved', resource_id: nil)
    reservation.update!(reserved_by: 'someone-else')

    expect(registration.call.error_message).to eq described_class::NOT_OURS
    expect(a_request(:any, /#{base}/)).not_to have_been_made
    expect(reservation.reload.resource_id).to be_nil
  end

  it 'claims a reserved DOI the work was saved with' do
    work.doi = ['10.5072/reserved']
    Hyrax.persister.save(resource: work)
    record_for('10.5072/reserved', resource_id: nil).update!(reserved_for: work.id.to_s)
    stub_submit(doi: '10.5072/reserved')

    expect(registration.call).to be_success
    expect(records.pluck(:value)).to eq ['10.5072/reserved']
  end
end
