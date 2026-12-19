# frozen_string_literal: true
module Hyrax
  module DOI
    class DataCiteClient
      attr_reader :username, :password, :prefix, :mode

      TEST_BASE_URL = 'https://api.test.datacite.org/'
      PRODUCTION_BASE_URL = 'https://api.datacite.org/'

      TEST_MDS_URL = 'https://mds.test.datacite.org/'
      PRODUCTION_MDS_URL = 'https://mds.datacite.org/'

      TIMEOUTS = { open_timeout: 5, timeout: 15 }.freeze

      JSON_API_TYPE = 'application/vnd.api+json'

      # DataCite moves a DOI between states by an explicit `event` rather than by side
      # effects of metadata operations. Omitting it leaves the state alone, so a new DOI
      # stays draft -- the only state a DOI can be deleted from.
      EVENTS = { register: 'register', publish: 'publish', hide: 'hide' }.freeze

      Record = Data.define(:doi, :state, :attributes)

      def initialize(username:, password:, prefix:, mode: :production)
        @username = username
        @password = password
        @prefix = prefix
        @mode = mode
      end

      # Is DataCite reachable? The heartbeat endpoint answers regardless of who is
      # asking, so this says nothing about whether the credentials work.
      def heartbeat
        response = connection.get('heartbeat')
        return PingResult.new(success: true, message: 'DataCite is reachable.') if response.status == 200

        PingResult.new(success: false, message: "DataCite returned #{response.status}.")
      rescue Faraday::Error => e
        PingResult.new(success: false, message: "Could not reach DataCite: #{e.message}")
      end

      # Asks the older MDS API, because the REST API answers 200 to a read whoever is
      # asking and so cannot reveal a wrong password.
      def verify_credentials
        response = build_connection(mds_url).head('doi')
        case response.status
        when 200, 204 then PingResult.new(success: true, message: 'DataCite accepted these credentials.')
        when 401, 403 then PingResult.new(success: false, message: 'DataCite rejected these credentials.')
        else PingResult.new(success: false, message: "DataCite returned #{response.status}.")
        end
      rescue Faraday::Error => e
        PingResult.new(success: false, message: "Could not reach DataCite: #{e.message}")
      end

      def verify_prefix
        response = connection.get('client-prefixes', 'client-id' => username.to_s.downcase, 'prefix-id' => prefix)
        return PingResult.new(success: false, message: "DataCite returned #{response.status}.") unless response.status == 200

        assigned = JSON.parse(response.body.presence || '{}')['data'].present?
        return PingResult.new(success: true, message: 'DataCite accepted these credentials and prefix.') if assigned

        PingResult.new(success: false, message: "The prefix #{prefix} is not assigned to this DataCite account.")
      rescue Faraday::Error => e
        PingResult.new(success: false, message: "Could not reach DataCite: #{e.message}")
      end

      # Reserves a DOI with no metadata and no url. Sending only the prefix lets DataCite
      # assign the suffix.
      def create_draft_doi
        body = { data: { type: 'dois', attributes: { prefix: } } }.to_json
        response = reaching_datacite(repeatable: false) { connection.post('dois', body) }
        raise Error.new('Failed creating draft DOI', response) unless response.status == 201

        parse(response).doi
      end

      # Creates or updates a DOI in one idempotent call.
      def put_doi(doi, attributes:, event: nil)
        payload = attributes.dup
        payload[:event] = event if event.present?

        response = put("dois/#{doi}", data: { type: 'dois', attributes: payload })
        raise Error.new("Failed submitting DOI #{doi}", response) unless response.status.in?([200, 201])

        parse(response)
      end

      # @return [Record, nil] nil when DataCite has no such DOI
      def get_doi(doi)
        response = reaching_datacite { connection.get("dois/#{doi}") }
        return nil if response.status == 404
        raise Error.new("Failed fetching DOI #{doi}", response) unless response.status == 200

        parse(response)
      end

      # Only drafts can be deleted; registered and findable DOIs are permanent.
      def delete_doi(doi)
        response = reaching_datacite { connection.delete("dois/#{doi}") }
        raise Error.new("Failed deleting DOI #{doi}", response) unless response.status.in?([200, 204])

        true
      end

      private

      def put(path, body)
        reaching_datacite { connection.put(path, body.to_json) }
      end

      # A lost reply to a request that creates something is not safe to repeat: DataCite may
      # have created it.
      def reaching_datacite(repeatable: true)
        yield
      rescue Faraday::Error => e
        raise ConnectionError.new("Could not reach DataCite: #{e.message}",
                                  transient: repeatable || !e.is_a?(Faraday::TimeoutError))
      end

      def parse(response)
        data = JSON.parse(response.body.presence || '{}')['data'] || {}
        attributes = data['attributes'] || {}
        Record.new(doi: data['id'], state: attributes['state'], attributes:)
      end

      # Memoized: a new connection per call rebuilds the middleware stack and forfeits
      # keep-alive, and a work update can make several requests.
      def connection
        @connection ||= build_connection(base_url)
      end

      def build_connection(url)
        Faraday.new(url:, headers: { 'Content-Type' => JSON_API_TYPE }, request: TIMEOUTS) do |c|
          c.request(:authorization, :basic, username, password)
          c.adapter(Faraday.default_adapter)
        end
      end

      def production?
        mode&.to_sym == :production
      end

      def base_url
        production? ? PRODUCTION_BASE_URL : TEST_BASE_URL
      end

      def mds_url
        production? ? PRODUCTION_MDS_URL : TEST_MDS_URL
      end
    end
  end
end
