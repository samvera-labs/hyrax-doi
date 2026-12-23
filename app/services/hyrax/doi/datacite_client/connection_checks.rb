# frozen_string_literal: true
module Hyrax
  module DOI
    class DataCiteClient
      # Checks an operator can run before minting. Each answers one question, so an outage, a
      # bad password and a wrong prefix produce different messages.
      module ConnectionChecks
        TEST_MDS_URL = 'https://mds.test.datacite.org/'
        PRODUCTION_MDS_URL = 'https://mds.datacite.org/'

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

        # Reads a public listing, so it says nothing about the credentials.
        def verify_prefix
          response = connection.get('client-prefixes', 'client-id' => username.to_s.downcase, 'prefix-id' => prefix)
          return PingResult.new(success: false, message: "DataCite returned #{response.status}.") unless response.status == 200

          assigned = JSON.parse(response.body.presence || '{}')['data'].present?
          return PingResult.new(success: true, message: "The prefix #{prefix} is assigned to this DataCite account.") if assigned

          PingResult.new(success: false, message: "The prefix #{prefix} is not assigned to this DataCite account.")
        rescue Faraday::Error => e
          PingResult.new(success: false, message: "Could not reach DataCite: #{e.message}")
        end

        private

        def mds_url
          production? ? PRODUCTION_MDS_URL : TEST_MDS_URL
        end
      end
    end
  end
end
