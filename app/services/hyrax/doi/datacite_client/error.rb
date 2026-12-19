# frozen_string_literal: true
module Hyrax
  module DOI
    class DataCiteClient
      class Error < Hyrax::DOI::Error
        attr_reader :status, :errors

        def initialize(msg = '', response = nil)
          if response
            @status = response.status
            @errors = extract_errors(response)
            msg += " -- #{@status}"
            msg += ": #{@errors.join('; ')}" if @errors.any?
          end

          super(msg)
        end

        def transient?
          status == 429 || status.to_i >= 500
        end

        private

        # JSON:API returns errors as [{source:, title:}, ...]. Keeping source and title
        # together is what makes the message name the offending field.
        def extract_errors(response)
          body = JSON.parse(response.body.presence || '{}')
          Array(body['errors']).map do |error|
            [error['source'], error['title'] || error['detail']].compact.join(' ')
          end
        rescue JSON::ParserError
          []
        end
      end
    end
  end
end
