# frozen_string_literal: true
module Hyrax
  module DOI
    # Reads from the environment, e.g. DATACITE_PREFIX. An application that keeps credentials
    # elsewhere replaces it.
    class EnvCredentialStore < CredentialStore
      def fetch(provider:)
        env = provider.to_s.upcase
        Credentials.new(provider: provider.to_s,
                        prefix: ENV.fetch("#{env}_PREFIX", nil),
                        username: ENV.fetch("#{env}_USERNAME", nil),
                        password: ENV.fetch("#{env}_PASSWORD", nil),
                        mode: ENV.fetch("#{env}_MODE", nil))
      end
    end
  end
end
