# frozen_string_literal: true
require 'rails_helper'

RSpec.describe Hyrax::DOI::HyraxDOIController, type: :controller do
  routes { Hyrax::DOI::Engine.routes }

  let(:user) { create(:user) }
  let(:credentials) do
    Hyrax::DOI::Credentials.new(provider: 'datacite', prefix: '10.5072',
                                username: 'u', password: 'p', mode: 'test')
  end

  before do
    store = Class.new(Hyrax::DOI::CredentialStore) do
      def fetch(provider:)
        Hyrax::DOI::Credentials.new(provider:, prefix: '10.5072',
                                    username: 'u', password: 'p', mode: 'test')
      end
    end
    Hyrax::DOI.configure { |config| config.credential_store = store.new }
    allow_any_instance_of(Hyrax::Ability).to receive(:can_create_any_work?).and_return(true)
    sign_in user
  end

  after { Hyrax::DOI.reset_config! }

  describe 'POST #create_draft_doi' do
    let(:base) { 'https://api.test.datacite.org' }

    it 'returns the minted DOI as JSON' do
      stub_request(:post, "#{base}/dois")
        .to_return(status: 201, body: { data: { id: '10.5072/new-draft' } }.to_json)

      post :create_draft_doi, format: :json

      expect(response).to have_http_status(:created)
      expect(response.parsed_body['doi']).to eq '10.5072/new-draft'
    end

    it 'reports DataCite refusing without raising' do
      stub_request(:post, "#{base}/dois")
        .to_return(status: 422, body: { errors: [{ title: 'Prefix is not allowed' }] }.to_json)

      post :create_draft_doi, format: :json

      expect(response).to have_http_status(:bad_gateway)
      expect(response.parsed_body['error']).to match(/Prefix is not allowed/)
    end

    it 'refuses when DOI minting is switched off' do
      allow(Flipflop).to receive(:enabled?).with(:doi_minting).and_return(false)

      post :create_draft_doi, format: :json

      expect(response).to have_http_status(:service_unavailable)
      expect(response.parsed_body['error']).to be_present
    end

    it 'refuses a user who cannot deposit' do
      allow(controller.current_ability).to receive(:can_create_any_work?).and_return(false)

      post :create_draft_doi, format: :json
      expect(response).to have_http_status(:forbidden)
    end

    # Without a local record the reserved DOI exists only at DataCite, so an abandoned form
    # leaves an orphan nothing can find again.
    it 'records the reservation so it is not an orphan' do
      stub_request(:post, "#{base}/dois")
        .to_return(status: 201, body: { data: { id: '10.5072/new-draft' } }.to_json)

      post :create_draft_doi, format: :json

      record = Hyrax::DOI::PersistentIdentifier.find_by(value: '10.5072/new-draft')
      expect(record).to be_present
      expect(record.state).to eq 'draft'
      expect(record.resource_id).to be_nil
      expect(record).to have_attributes(reserved_by: user.user_key, reserved_for: nil)
    end

    describe 'from the edit form of a work' do
      let(:work) { Hyrax.persister.save(resource: DOIWork.new(title: ['Being edited'])) }

      before do
        stub_request(:post, "#{base}/dois")
          .to_return(status: 201, body: { data: { id: '10.5072/new-draft' } }.to_json)
      end

      it 'reserves the DOI for that work' do
        allow(controller.current_ability).to receive(:can?).with(:edit, anything).and_return(true)

        post :create_draft_doi, params: { work_id: work.id }, format: :json

        expect(Hyrax::DOI::PersistentIdentifier.find_by(value: '10.5072/new-draft').reserved_for).to eq work.id.to_s
      end

      it 'refuses a work type that cannot register a DOI, without creating a DOI' do
        plain = valkyrie_create(:hyrax_work, title: ['No DOIs here'])
        allow(controller.current_ability).to receive(:can?).with(:edit, anything).and_return(true)

        post :create_draft_doi, params: { work_id: plain.id }, format: :json

        expect(response).to have_http_status(:unprocessable_entity)
        expect(a_request(:post, "#{base}/dois")).not_to have_been_made
      end

      it 'refuses a work type with doi but no doi_requested_state, without creating a DOI' do
        stub_const('DOIOnlyWork', Class.new(Hyrax::Work) do
          def self.name = 'DOIOnlyWork'
          attribute :doi, Valkyrie::Types::Array.of(Valkyrie::Types::String)
        end)
        doi_only = DOIOnlyWork.new(id: 'doi-only', title: ['Shows DOIs only'])
        allow(Hyrax.query_service).to receive(:find_by).with(id: 'doi-only').and_return(doi_only)
        allow(controller.current_ability).to receive(:can?).with(:edit, anything).and_return(true)

        post :create_draft_doi, params: { work_id: 'doi-only' }, format: :json

        expect(response).to have_http_status(:unprocessable_entity)
        expect(a_request(:post, "#{base}/dois")).not_to have_been_made
      end

      it 'refuses a work type the policy excludes, without creating a DOI' do
        allow(controller.current_ability).to receive(:can?).with(:edit, anything).and_return(true)
        Hyrax::DOI.configure do |config|
          config.minting_policy = Hyrax::DOI::MintingPolicy.new(work_types: ['SomethingElse'])
        end

        post :create_draft_doi, params: { work_id: work.id }, format: :json

        expect(response).to have_http_status(:unprocessable_entity)
        expect(a_request(:post, "#{base}/dois")).not_to have_been_made
      end

      it 'answers 404 in JSON for a work that does not exist, without creating a DOI' do
        post :create_draft_doi, params: { work_id: 'no-such-work' }, format: :json

        expect(response).to have_http_status(:not_found)
        expect(response.parsed_body['error']).to include('no-such-work')
        expect(a_request(:post, "#{base}/dois")).not_to have_been_made
      end

      it 'refuses a user who cannot edit it, without creating a DOI' do
        allow(controller.current_ability).to receive(:can?).with(:edit, anything).and_return(false)

        post :create_draft_doi, params: { work_id: work.id }, format: :json

        expect(response).to have_http_status(:forbidden)
        expect(a_request(:post, "#{base}/dois")).not_to have_been_made
      end
    end
  end

  describe 'GET #autofill' do
    it 'returns the attributes a form can apply' do
      stub_request(:get, 'https://doi.org/10.1234/found')
        .to_return(status: 200,
                   body: { 'title' => 'Found', 'issued' => { 'date-parts' => [[2020]] } }.to_json)

      get :autofill, params: { doi: '10.1234/found' }, format: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['attributes'])
        .to include('title' => ['Found'], 'date_created' => ['2020'])
    end

    ['http://169.254.169.254/latest', '//internal.example/secret', 'https://doi.org@internal.example/10.1234/x',
     'not a doi'].each do |input|
      it "never requests #{input.inspect}, which is not a DOI" do
        requests = stub_request(:any, /.*/).to_return(status: 200, body: { 'title' => 'Internal' }.to_json)

        get :autofill, params: { doi: input }, format: :json

        expect(response).to have_http_status(:not_found)
        expect(requests).not_to have_been_requested
      end
    end

    it 'accepts a DOI pasted as a link' do
      stub_request(:get, 'https://doi.org/10.1234/found')
        .to_return(status: 200, body: { 'title' => 'Found' }.to_json)

      get :autofill, params: { doi: 'https://doi.org/10.1234/found' }, format: :json

      expect(response.parsed_body['attributes']).to include('title' => ['Found'])
    end

    it 'reports a DOI that does not resolve' do
      stub_request(:get, 'https://doi.org/10.1234/missing').to_return(status: 404)

      get :autofill, params: { doi: '10.1234/missing' }, format: :json

      expect(response).to have_http_status(:not_found)
    end

    it 'distinguishes a resolver outage from a missing DOI' do
      stub_request(:get, 'https://doi.org/10.1234/down').to_return(status: 503)

      get :autofill, params: { doi: '10.1234/down' }, format: :json

      expect(response).to have_http_status(:bad_gateway)
    end

    it 'refuses a user who cannot deposit' do
      allow(controller.current_ability).to receive(:can_create_any_work?).and_return(false)

      get :autofill, params: { doi: '10.1234/found' }, format: :json

      expect(response).to have_http_status(:forbidden)
    end
  end
end
