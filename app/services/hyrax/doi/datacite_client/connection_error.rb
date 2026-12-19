# frozen_string_literal: true
module Hyrax
  module DOI
    class DataCiteClient
      class ConnectionError < Error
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
