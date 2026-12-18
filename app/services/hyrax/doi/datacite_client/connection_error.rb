# frozen_string_literal: true
module Hyrax
  module DOI
    class DataCiteClient
      class ConnectionError < Error
        # Failures that happen before a request is sent, so repeating it cannot repeat its effect.
        UNSENT = [Errno::ECONNREFUSED, Errno::EHOSTUNREACH, Errno::ENETUNREACH, SocketError, Net::OpenTimeout].freeze

        # Faraday reports a connection dropped after sending the request as it reports one never
        # made, so only the error it wraps tells them apart.
        def self.unsent?(faraday_error)
          UNSENT.any? { |failure| faraday_error.wrapped_exception.is_a?(failure) }
        end

        def initialize(message, transient: true)
          super(message)
          @transient = transient
        end

        def transient?
          @transient
        end
      end
    end
  end
end
