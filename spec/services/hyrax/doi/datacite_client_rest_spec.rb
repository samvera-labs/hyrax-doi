# frozen_string_literal: true
require 'rails_helper'

RSpec.describe Hyrax::DOI::DataCiteClient, 'REST v2' do
  subject(:client) do
    described_class.new(username: 'REPO.TEST', password: 'secret', prefix: '10.5072', mode: :test)
  end

  let(:base) { 'https://api.test.datacite.org' }
  let(:attributes) { { titles: [{ title: 'A Work' }], url: 'https://repo.example.edu/works/1' } }

  describe '#create_draft_doi' do
    it 'posts only a prefix, so DataCite assigns the suffix' do
      request = stub_request(:post, "#{base}/dois")
                .with(body: { data: { type: 'dois', attributes: { prefix: '10.5072' } } }.to_json)
                .to_return(status: 201, body: { data: { id: '10.5072/abc-123' } }.to_json)

      expect(client.create_draft_doi).to eq '10.5072/abc-123'
      expect(request).to have_been_requested
    end

    it 'raises with DataCite\'s own message when it refuses' do
      stub_request(:post, "#{base}/dois")
        .to_return(status: 422, body: { errors: [{ title: 'Prefix is not allowed' }] }.to_json)

      expect { client.create_draft_doi }
        .to raise_error(Hyrax::DOI::DataCiteClient::Error, /Prefix is not allowed/)
    end

    it "raises an error that rescuing the gem's own errors catches" do
      stub_request(:post, "#{base}/dois").to_return(status: 422, body: '{}')

      expect { client.create_draft_doi }.to raise_error(Hyrax::DOI::Error)
    end
  end

  describe '#put_doi' do
    # One idempotent call replaces the metadata/url/status sequence the MDS API needed.
    it 'sends attributes and no event for a draft' do
      request = stub_request(:put, "#{base}/dois/10.5072/abc")
                .with { |req| JSON.parse(req.body).dig('data', 'attributes').exclude?('event') }
                .to_return(status: 200, body: { data: { id: '10.5072/abc', attributes: { state: 'draft' } } }.to_json)

      client.put_doi('10.5072/abc', attributes:)
      expect(request).to have_been_requested
    end

    %w[register publish hide].each do |event|
      it "sends event #{event} when asked" do
        request = stub_request(:put, "#{base}/dois/10.5072/abc")
                  .with { |req| JSON.parse(req.body).dig('data', 'attributes', 'event') == event }
                  .to_return(status: 200, body: { data: { id: '10.5072/abc', attributes: { state: 'findable' } } }.to_json)

        client.put_doi('10.5072/abc', attributes:, event:)
        expect(request).to have_been_requested
      end
    end

    it 'returns the state DataCite reports rather than the state we asked for' do
      stub_request(:put, "#{base}/dois/10.5072/abc")
        .to_return(status: 200, body: { data: { id: '10.5072/abc', attributes: { state: 'registered' } } }.to_json)

      expect(client.put_doi('10.5072/abc', attributes:, event: 'publish').state).to eq 'registered'
    end

    it 'surfaces field-level validation errors' do
      stub_request(:put, "#{base}/dois/10.5072/abc")
        .to_return(status: 422,
                   body: { errors: [{ source: 'creators', title: 'cannot be blank' },
                                    { source: 'publisher', title: 'cannot be blank' }] }.to_json)

      expect { client.put_doi('10.5072/abc', attributes:) }
        .to raise_error(Hyrax::DOI::DataCiteClient::Error, /creators.*publisher/m)
    end
  end

  describe '#get_doi' do
    it 'reports the current state' do
      stub_request(:get, "#{base}/dois/10.5072/abc")
        .to_return(status: 200, body: { data: { id: '10.5072/abc', attributes: { state: 'findable' } } }.to_json)

      expect(client.get_doi('10.5072/abc').state).to eq 'findable'
    end

    it 'returns nil for a DOI DataCite does not have' do
      stub_request(:get, "#{base}/dois/10.5072/nope").to_return(status: 404, body: '{}')
      expect(client.get_doi('10.5072/nope')).to be_nil
    end
  end

  describe '#delete_doi' do
    it 'deletes a draft' do
      stub_request(:delete, "#{base}/dois/10.5072/abc").to_return(status: 204, body: '')
      expect(client.delete_doi('10.5072/abc')).to be true
    end

    # DataCite only permits deleting drafts; registered and findable DOIs are permanent.
    it 'raises when DataCite refuses to delete a registered DOI' do
      stub_request(:delete, "#{base}/dois/10.5072/abc")
        .to_return(status: 405, body: { errors: [{ title: 'Method not allowed' }] }.to_json)

      expect { client.delete_doi('10.5072/abc') }.to raise_error(Hyrax::DOI::DataCiteClient::Error)
    end
  end

  describe '#verify_credentials' do
    let(:mds) { 'https://mds.test.datacite.org/doi' }

    # DataCite's REST DOI list answers 200 to anyone, so it cannot tell a wrong password.
    before { stub_request(:get, %r{#{base}/dois}).to_return(status: 200, body: { data: [] }.to_json) }

    it 'rejects credentials DataCite does not recognize' do
      stub_request(:head, mds).to_return(status: 401)

      result = client.verify_credentials
      expect(result).to be_failure
      expect(result.message).to match(/rejected these credentials/)
    end

    [200, 204].each do |status|
      it "accepts credentials when DataCite answers #{status}" do
        stub_request(:head, mds).with(basic_auth: %w[REPO.TEST secret]).to_return(status:)

        expect(client.verify_credentials).to be_success
      end
    end

    it 'reports an outage as an outage, not as bad credentials' do
      stub_request(:head, mds).to_timeout

      expect(client.verify_credentials.message).to match(/Could not reach DataCite/)
    end

    it 'checks production credentials against the production host' do
      request = stub_request(:head, 'https://mds.datacite.org/doi').to_return(status: 200)

      described_class.new(username: 'u', password: 'p', prefix: '10.5072', mode: :production).verify_credentials
      expect(request).to have_been_requested
    end
  end

  describe '#verify_prefix' do
    def stub_prefixes(data)
      stub_request(:get, "#{base}/client-prefixes")
        .with(query: { 'client-id' => 'repo.test', 'prefix-id' => '10.5072' })
        .to_return(status: 200, body: { data: }.to_json)
    end

    it 'accepts a prefix assigned to the account' do
      stub_prefixes([{ id: 'some-uuid', type: 'client-prefixes' }])

      expect(client.verify_prefix).to be_success
    end

    it 'claims nothing about the credentials, which a public listing cannot check' do
      stub_prefixes([{ id: 'some-uuid', type: 'client-prefixes' }])

      expect(client.verify_prefix.message).to include('10.5072').and(satisfy { |message| !message.match?(/credentials/i) })
    end

    it 'names a prefix the account does not have' do
      stub_prefixes([])

      result = client.verify_prefix
      expect(result).to be_failure
      expect(result.message).to include('10.5072')
    end

    it 'does not call the prefix wrong when DataCite could not answer' do
      stub_request(:get, %r{#{base}/client-prefixes}).to_return(status: 503)

      expect(client.verify_prefix.message).to match(/503/)
    end
  end

  describe 'inspecting the client' do
    let(:basic_auth) { Base64.strict_encode64('REPO.TEST:secret') }

    before do
      stub_request(:get, "#{base}/heartbeat").to_return(status: 200)
      client.heartbeat
    end

    it 'omits the password and the connection that carries it' do
      expect(client.inspect).not_to include('secret', basic_auth)
      expect(client.inspect).to include('10.5072')
    end

    it 'omits them from pretty_inspect, which pp and the console use' do
      expect(client.pretty_inspect).not_to include('secret', basic_auth)
    end
  end

  describe 'the legacy MDS API' do
    it 'is gone' do
      %i[put_metadata delete_metadata get_metadata get_url register_url delete_draft_doi].each do |method|
        expect(client).not_to respond_to(method)
      end
    end
  end

  describe 'failures worth retrying' do
    def error_from
      client.put_doi('10.5072/abc', attributes:)
    rescue Hyrax::DOI::DataCiteClient::Error => e
      e
    end

    it 'reports a timeout as its own error class, so callers rescue one thing' do
      stub_request(:put, "#{base}/dois/10.5072/abc").to_timeout
      expect(error_from).to be_transient
    end

    [429, 500, 503].each do |status|
      it "treats #{status} as temporary" do
        stub_request(:put, "#{base}/dois/10.5072/abc").to_return(status:, body: '')
        expect(error_from).to be_transient
      end
    end

    it 'treats rejected metadata as permanent' do
      stub_request(:put, "#{base}/dois/10.5072/abc").to_return(status: 422, body: '{}')
      expect(error_from).not_to be_transient
    end
  end

  describe 'a DOI with characters that mean something in a URL' do
    { '10.5072/a#b' => '10.5072/a%23b', '10.5072/a?b' => '10.5072/a%3Fb', '10.5072/a%41' => '10.5072/a%2541',
      '10.5072/a b' => '10.5072/a%20b', '10.5072/../x' => '10.5072%2F..%2Fx' }.each do |doi, path|
      it "fetches #{doi.inspect} rather than another record" do
        request = stub_request(:get, "#{base}/dois/#{path}").to_return(status: 404, body: '{}')

        client.get_doi(doi)

        expect(request).to have_been_requested
      end
    end

    it 'updates and deletes that DOI rather than another record' do
      path = "#{base}/dois/10.5072%2F..%2Fx"
      update = stub_request(:put, path).to_return(status: 200, body: { data: { id: '10.5072/../x' } }.to_json)
      delete = stub_request(:delete, path).to_return(status: 204, body: '')

      client.put_doi('10.5072/../x', attributes:)
      client.delete_doi('10.5072/../x')

      expect([update, delete]).to all(have_been_requested)
    end
  end

  describe 'a failed reservation, which DataCite may have made' do
    def reservation_error
      client.create_draft_doi
    rescue Hyrax::DOI::DataCiteClient::Error => e
      e
    end

    [Errno::ECONNRESET, EOFError, Net::HTTPBadResponse].each do |failure|
      it "is not retried after #{failure}, which can follow the request" do
        stub_request(:post, "#{base}/dois").to_raise(failure)
        expect(reservation_error).not_to be_transient
      end
    end

    [Errno::ECONNREFUSED, SocketError, Net::OpenTimeout].each do |failure|
      it "is retried after #{failure}, which means nothing was sent" do
        stub_request(:post, "#{base}/dois").to_raise(failure)
        expect(reservation_error).to be_transient
      end
    end

    [500, 502, 504].each do |status|
      it "is not retried after a #{status}, which a gateway can send once DataCite has made it" do
        stub_request(:post, "#{base}/dois").to_return(status:, body: '')
        expect(reservation_error).not_to be_transient
      end
    end

    [429, 503].each do |status|
      it "is retried after a #{status}, which means it was not processed" do
        stub_request(:post, "#{base}/dois").to_return(status:, body: '')
        expect(reservation_error).to be_transient
      end
    end
  end

  describe 'connection reuse' do
    it 'builds one Faraday connection rather than one per call' do
      expect(client.send(:connection)).to be client.send(:connection)
    end
  end

  it 'talks to the test host when no mode is given, so a misconfiguration cannot mint real DOIs' do
    request = stub_request(:post, "#{base}/dois").to_return(status: 201, body: { data: { id: '10.5072/x' } }.to_json)

    described_class.new(username: 'u', password: 'p', prefix: '10.5072').create_draft_doi
    expect(request).to have_been_requested
  end

  describe 'production mode' do
    subject(:client) do
      described_class.new(username: 'u', password: 'p', prefix: '10.5072', mode: :production)
    end

    it 'talks to the production host' do
      request = stub_request(:post, 'https://api.datacite.org/dois')
                .to_return(status: 201, body: { data: { id: '10.5072/x' } }.to_json)

      client.create_draft_doi
      expect(request).to have_been_requested
    end
  end
end
