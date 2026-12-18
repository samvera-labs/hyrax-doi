# frozen_string_literal: true
require 'rails_helper'

RSpec.describe Hyrax::DOI::DataCiteRegistrar, 'registering' do
  before do
    stub_const('RegisteredWork', Class.new(Hyrax::Work) do
      def self.name = 'RegisteredWork'
      attribute :doi, Valkyrie::Types::Array.of(Valkyrie::Types::String)
      attribute :doi_requested_state, Valkyrie::Types::String
      attribute :creator, Valkyrie::Types::Array.of(Valkyrie::Types::String)
      attribute :publisher, Valkyrie::Types::Array.of(Valkyrie::Types::String)
      attribute :date_created, Valkyrie::Types::Array.of(Valkyrie::Types::String)
      attribute :resource_type, Valkyrie::Types::Array.of(Valkyrie::Types::String)
    end)
    allow(Rails.application.routes.url_helpers).to receive(:polymorphic_url)
      .and_return('https://repo.example.edu/works/abc')
    if origin
      Hyrax::DOI::PersistentIdentifier.create!(resource_id: 'abc', resource_type: 'RegisteredWork', scheme: 'doi',
                                               provider: 'datacite', value: '10.5072/abc', origin:)
    end
  end

  let(:origin) { 'minted' }

  subject(:registrar) { described_class.new(credentials:) }

  let(:credentials) do
    Hyrax::DOI::Credentials.new(provider: 'datacite', prefix: '10.5072',
                                username: 'u', password: 'p', mode: 'test')
  end

  # Visibility is derived from read_groups rather than stored, so it has to be assigned
  # after construction -- passing it to .new does nothing.
  let(:work) do
    RegisteredWork.new(id: 'abc', title: ['A Work'], creator: ['Smith, Jane'],
                       publisher: ['Example Library'], date_created: ['2026'],
                       resource_type: ['Dataset'], doi: ['10.5072/abc'],
                       doi_requested_state: status).tap do |resource|
      resource.visibility = visibility
    end
  end

  let(:status) { 'draft' }
  let(:visibility) { 'open' }
  let(:base) { 'https://api.test.datacite.org' }

  def stub_put(state: 'draft')
    stub_request(:put, "#{base}/dois/10.5072/abc")
      .to_return(status: 200,
                 body: { data: { id: '10.5072/abc', attributes: { state: } } }.to_json)
  end

  def stub_current(state)
    stub_request(:get, "#{base}/dois/10.5072/abc")
      .to_return(status: 200,
                 body: { data: { id: '10.5072/abc', attributes: { state: } } }.to_json)
  end

  def event_sent
    put = WebMock::RequestRegistry.instance.requested_signatures.hash.keys.find { |sig| sig.method == :put }
    raise 'No update was sent to DataCite' if put.nil?

    JSON.parse(put.body.to_s.presence || '{}').dig('data', 'attributes', 'event')
  end

  describe 'updating a DOI the work already holds' do
    let(:status) { nil }

    it 'sends the work-s metadata even with no minting intent' do
      stub_put
      registrar.register!(object: work)

      expect(WebMock).to have_requested(:put, "#{base}/dois/10.5072/abc")
    end

    it 'sends no event, so a reserved draft stays a draft' do
      stub_put
      registrar.register!(object: work)

      expect(event_sent).to be_nil
    end

    it 'updates a work type that has no doi_requested_state' do
      stub_const('StatelessWork', Class.new(Hyrax::Work) do
        def self.name = 'StatelessWork'
        attribute :doi, Valkyrie::Types::Array.of(Valkyrie::Types::String)
      end)
      stateless = StatelessWork.new(id: 'abc', title: ['A Work'], doi: ['10.5072/abc'])
      stateless.visibility = visibility
      stub_put

      registrar.register!(object: stateless)

      expect(event_sent).to be_nil
    end

    it 'records the state DataCite reports, when the caller does not' do
      stub_put(state: 'registered')
      registrar.register!(object: work)

      expect(Hyrax::DOI::PersistentIdentifier.find_by(value: '10.5072/abc').state).to eq 'registered'
    end

    context 'when the DOI was issued elsewhere' do
      let(:origin) { 'external' }

      it 'leaves it alone, since it is not ours to describe' do
        result = registrar.register!(object: work)

        expect(result).not_to be_failure
        expect(a_request(:put, %r{#{base}/dois})).not_to have_been_made
      end
    end

    it 'still mints nothing for a work with no DOI at all' do
      no_doi = RegisteredWork.new(id: 'xyz', title: ['No DOI'], doi_requested_state: nil)

      result = registrar.register!(object: no_doi)

      expect(result.identifier).to be_nil
      expect(WebMock).not_to have_requested(:post, "#{base}/dois")
    end
  end

  describe 'the event sent for each intent' do
    def event_for(intent:, visibility:, from:, awaiting_approval: false)
      work.doi_requested_state = intent
      work.visibility = visibility
      work.state = Hyrax::ResourceStatus::INACTIVE if awaiting_approval
      stub_current(from)
      stub_put
      registrar.register!(object: work)
      event_sent
    end

    {
      'findable' => {
        'open' => { 'draft' => 'publish', 'registered' => 'publish', 'findable' => nil },
        'restricted' => { 'draft' => 'register', 'registered' => nil, 'findable' => 'hide' }
      },
      'registered' => {
        'open' => { 'draft' => 'register', 'registered' => nil, 'findable' => 'hide' },
        'restricted' => { 'draft' => 'register', 'registered' => nil, 'findable' => 'hide' }
      },
      'draft' => {
        'open' => { 'draft' => nil, 'registered' => nil, 'findable' => nil },
        'restricted' => { 'draft' => nil, 'registered' => nil, 'findable' => 'hide' }
      },
      nil => {
        'open' => { 'draft' => nil, 'registered' => nil, 'findable' => nil },
        'restricted' => { 'draft' => nil, 'registered' => nil, 'findable' => 'hide' }
      }
    }.each do |intent, visibilities|
      visibilities.each do |visibility, transitions|
        transitions.each do |from, event|
          it "sends #{event || 'no event'} for a #{visibility} work asking for #{intent || 'nothing'} whose DOI is #{from}" do
            expect(event_for(intent:, visibility:, from:)).to eq event
          end
        end
      end
    end

    %w[findable registered].each do |intent|
      it "leaves a draft alone while a work asking for #{intent} awaits approval, since registering is permanent" do
        expect(event_for(intent:, visibility: 'open', from: 'draft', awaiting_approval: true)).to be_nil
      end

      it "hides a findable DOI when a work asking for #{intent} goes back to awaiting approval" do
        expect(event_for(intent:, visibility: 'open', from: 'findable', awaiting_approval: true)).to eq 'hide'
      end
    end

    context 'when review has moved the work but it is not yet saved as inactive' do
      def entering_review_state(service)
        state = create(:workflow_state, name: 'review_state')
        action = create(:workflow_action, workflow: state.workflow, resulting_workflow_state: state)
        Sipity::Method.create!(workflow_action: action, service_name: service, weight: 1)
        create(:sipity_entity, proxy_for: work, workflow_state: state)
      end

      it 'leaves a draft alone' do
        entering_review_state('Hyrax::Workflow::DeactivateObject')
        expect(event_for(intent: 'findable', visibility: 'open', from: 'draft')).to be_nil
      end

      it 'hides a findable DOI' do
        entering_review_state('Hyrax::Workflow::DeactivateObject')
        expect(event_for(intent: 'findable', visibility: 'open', from: 'findable')).to eq 'hide'
      end

      it 'publishes once the workflow has approved it' do
        entering_review_state('Hyrax::Workflow::ActivateObject')
        expect(event_for(intent: 'findable', visibility: 'open', from: 'draft')).to eq 'publish'
      end
    end

    it 'treats a DOI DataCite does not have yet as a draft' do
      work.doi_requested_state = 'findable'
      stub_request(:get, "#{base}/dois/10.5072/abc").to_return(status: 404, body: '{}')
      stub_put
      registrar.register!(object: work)

      expect(event_sent).to eq 'publish'
    end
  end

  describe 'the result' do
    let(:status) { 'findable' }

    before { stub_current('draft') }

    it 'reports the state DataCite gave back, not the state requested' do
      stub_put(state: 'registered')
      result = registrar.register!(object: work)

      expect(result.state).to eq 'registered'
      expect(result).to be_success
      expect(result).to be_changed
    end

    it 'carries the identifier' do
      stub_put(state: 'findable')
      expect(registrar.register!(object: work).identifier).to eq '10.5072/abc'
    end

    it 'reports DataCite\'s field-level errors rather than raising' do
      stub_request(:put, "#{base}/dois/10.5072/abc")
        .to_return(status: 422, body: { errors: [{ source: 'creators', title: 'cannot be blank' }] }.to_json)

      result = registrar.register!(object: work)
      expect(result).to be_failure
      expect(result.error_message).to match(/creators/)
    end
  end

  describe 'when the work type is excluded from minting' do
    let(:status) { nil }

    it 'returns the existing DOI without calling DataCite' do
      Hyrax::DOI.configure do |config|
        config.minting_policy = Hyrax::DOI::MintingPolicy.new(work_types: ['SomethingElse'])
      end

      result = registrar.register!(object: work)

      expect(result.identifier).to eq '10.5072/abc'
      expect(result).not_to be_changed
      expect(a_request(:put, %r{#{base}/dois})).not_to have_been_made
    end
  end

  describe 'when the work has no DOI yet' do
    let(:origin) { nil }
    let(:work) do
      RegisteredWork.new(id: 'abc', title: ['A Work'], creator: ['Smith, Jane'],
                         publisher: ['Example Library'], date_created: ['2026'],
                         resource_type: ['Dataset'], doi_requested_state: 'draft')
    end

    it 'mints a draft first, then submits' do
      stub_request(:post, "#{base}/dois")
        .to_return(status: 201, body: { data: { id: '10.5072/new' } }.to_json)
      stub_request(:get, "#{base}/dois/10.5072/new")
        .to_return(status: 200, body: { data: { id: '10.5072/new', attributes: { state: 'draft' } } }.to_json)
      stub_request(:put, "#{base}/dois/10.5072/new")
        .to_return(status: 200, body: { data: { id: '10.5072/new', attributes: { state: 'draft' } } }.to_json)

      expect(registrar.register!(object: work).identifier).to eq '10.5072/new'
    end

    it 'records the new DOI as minted here when the caller does not, as Hyrax\'s dispatcher does not' do
      stub_request(:post, "#{base}/dois")
        .to_return(status: 201, body: { data: { id: '10.5072/new' } }.to_json)
      stub_request(:get, "#{base}/dois/10.5072/new")
        .to_return(status: 200, body: { data: { id: '10.5072/new', attributes: { state: 'draft' } } }.to_json)
      stub_request(:put, "#{base}/dois/10.5072/new")
        .to_return(status: 200, body: { data: { id: '10.5072/new', attributes: { state: 'draft' } } }.to_json)

      registrar.register!(object: work)

      expect(Hyrax::DOI::PersistentIdentifier.find_by(value: '10.5072/new'))
        .to have_attributes(origin: 'minted', resource_id: 'abc')
    end

    it 'records the state DataCite reports once the metadata is sent, when the caller does not' do
      stub_request(:post, "#{base}/dois")
        .to_return(status: 201, body: { data: { id: '10.5072/new' } }.to_json)
      stub_request(:get, "#{base}/dois/10.5072/new")
        .to_return(status: 200, body: { data: { id: '10.5072/new', attributes: { state: 'draft' } } }.to_json)
      stub_request(:put, "#{base}/dois/10.5072/new")
        .to_return(status: 200, body: { data: { id: '10.5072/new', attributes: { state: 'registered' } } }.to_json)

      registrar.register!(object: work)

      expect(Hyrax::DOI::PersistentIdentifier.find_by(value: '10.5072/new').state).to eq 'registered'
    end
  end

  describe 'when creating the DOI fails' do
    let(:origin) { nil }
    let(:work) { RegisteredWork.new(id: 'abc', title: ['A Work'], doi_requested_state: 'draft') }

    it 'can be retried when DataCite was never reached' do
      stub_request(:post, "#{base}/dois").to_raise(Net::OpenTimeout)
      expect(registrar.register!(object: work)).to be_transient
    end

    it 'is not retried when the answer was lost, since the DOI may exist' do
      stub_request(:post, "#{base}/dois").to_raise(Net::ReadTimeout)

      result = registrar.register!(object: work)
      expect(result).to be_failure
      expect(result).not_to be_transient
    end
  end

  describe 'when required metadata is missing' do
    let(:status) { 'findable' }
    let(:work) do
      RegisteredWork.new(id: 'abc', title: ['A Work'], doi: ['10.5072/abc'],
                         doi_requested_state: 'findable').tap { |resource| resource.visibility = visibility }
    end

    # DataCite would reject this anyway; failing before the request names the fields.
    it 'says which fields are missing without calling DataCite' do
      result = registrar.register!(object: work)

      expect(result).to be_failure
      expect(result.error_message).to match(/publisher/)
      expect(a_request(:put, %r{#{base}/dois})).not_to have_been_made
    end

    context 'when the work is no longer public and its DOI is findable' do
      let(:visibility) { 'restricted' }

      it 'still hides the DOI, sending no metadata, and says which fields are missing' do
        stub_current('findable')
        stub_put(state: 'registered')

        result = registrar.register!(object: work)

        expect(a_request(:put, "#{base}/dois/10.5072/abc")
          .with(body: { data: { type: 'dois', attributes: { event: 'hide' } } }.to_json)).to have_been_made
        expect(result.error_message).to match(/publisher/)
        expect(result).to have_attributes(state: 'registered', changed?: true)
      end
    end
  end
end
