# frozen_string_literal: true
module Hyrax
  module DOI
    class DataCiteClient
      include ConnectionChecks

      attr_reader :username, :password, :prefix, :mode

      TEST_BASE_URL = 'https://api.test.datacite.org/'
      PRODUCTION_BASE_URL = 'https://api.datacite.org/'

      TIMEOUTS = { open_timeout: 5, timeout: 15 }.freeze

      JSON_API_TYPE = 'application/vnd.api+json'

      # DataCite moves a DOI between states by an explicit `event` rather than by side
      # effects of metadata operations. Omitting it leaves the state alone, so a new DOI
      # stays draft -- the only state a DOI can be deleted from.
      EVENTS = { register: 'register', publish: 'publish', hide: 'hide' }.freeze

      Record = Data.define(:doi, :state, :attributes)

      def initialize(username:, password:, prefix:, mode: :test)
        @username = username
        @password = password
        @prefix = prefix
        @mode = mode
      end

      # Redacted, like Credentials, so the password cannot reach a log or an exception report
      # by way of a stray inspect; the cached connection carries it too.
      def inspect
        "#<#{self.class.name} username=#{username.inspect} prefix=#{prefix.inspect} password=[REDACTED] mode=#{mode.inspect}>"
      end

      def pretty_print(printer)
        printer.text(inspect)
      end

      # Reserves a DOI with no metadata and no url. Sending only the prefix lets DataCite
      # assign the suffix.
      def create_draft_doi
        body = { data: { type: 'dois', attributes: { prefix: } } }.to_json
        response = reaching_datacite(repeatable: false) { connection.post('dois', body) }
        raise Error.new('Failed creating draft DOI', response, repeatable: false) unless response.status == 201

        parse(response).doi
      end

      # Creates or updates a DOI in one idempotent call.
      def put_doi(doi, attributes:, event: nil)
        payload = attributes.dup
        payload[:event] = event if event.present?

        response = reaching_datacite { connection.put(doi_path(doi), { data: { type: 'dois', attributes: payload } }.to_json) }
        raise Error.new("Failed submitting DOI #{doi}", response) unless response.status.in?([200, 201])

        parse(response)
      end

      # @return [Record, nil] nil when DataCite has no such DOI
      def get_doi(doi)
        response = reaching_datacite { connection.get(doi_path(doi)) }
        return nil if response.status == 404
        raise Error.new("Failed fetching DOI #{doi}", response) unless response.status == 200

        parse(response)
      end

      # Only drafts can be deleted; registered and findable DOIs are permanent.
      def delete_doi(doi)
        response = reaching_datacite { connection.delete(doi_path(doi)) }
        raise Error.new("Failed deleting DOI #{doi}", response) unless response.status.in?([200, 204])

        true
      end

      private

      # A request that creates something is safe to repeat only if it was never sent: after a
      # lost reply, DataCite may have created it.
      def reaching_datacite(repeatable: true)
        yield
      rescue Faraday::Error => e
        raise ConnectionError.new("Could not reach DataCite: #{e.message}",
                                  transient: repeatable || ConnectionError.unsent?(e))
      end

      # A DOI may contain characters such as #, ? and % that a URL would read as syntax. It
      # may also have a . or .. segment, which would be resolved away, so its slashes are
      # encoded then too; DataCite reads %2F as a slash.
      def doi_path(doi)
        parts = doi.split('/', -1)
        return "dois/#{ERB::Util.url_encode(doi)}" if parts.intersect?(%w[. ..])

        "dois/#{parts.map { |part| ERB::Util.url_encode(part) }.join('/')}"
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
    end
  end
end
