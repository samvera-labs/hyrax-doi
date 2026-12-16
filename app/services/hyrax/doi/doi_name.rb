# frozen_string_literal: true
module Hyrax
  module DOI
    # Recognizes a DOI among other text, so nothing else is ever looked up or treated as one.
    module DOIName
      LINK = %r{\A(?:https?://(?:dx\.|www\.)?doi\.org/|doi:\s*)}i
      # Broader than DOIBehavior::DOI_REGEX: older DOIs may contain characters such as < and >.
      NAME = %r{\A10\.\d{4,}(?:\.\d+)*/\S+\z}

      # @return [String, nil] the DOI without any link around it; nil when it is not one
      def self.parse(value)
        name = value.to_s.strip.sub(LINK, '')
        name if name.match?(NAME)
      end
    end
  end
end
