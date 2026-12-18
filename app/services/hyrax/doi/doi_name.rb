# frozen_string_literal: true
module Hyrax
  module DOI
    # Recognizes a DOI among other text, so nothing else is ever looked up or treated as one.
    module DOIName
      RESOLVER_LINK = %r{\Ahttps?://(?:dx\.|www\.)?doi\.org/}i
      DOI_PREFIX = /\Adoi:\s*/i
      # Anything after the prefix: older DOIs may contain characters such as < and >.
      NAME = %r{\A10\.\d{4,}(?:\.\d+)*/\S+\z}

      # @return [String, nil] the DOI without any link around it; nil when it is not one
      def self.parse(value)
        name = value.to_s.strip
        name = name.match?(RESOLVER_LINK) ? from_link(name) : name.sub(DOI_PREFIX, '')
        name if name&.valid_encoding? && name.match?(NAME)
      end

      # A link escapes characters such as # and ?, which a bare DOI may hold as they are, so
      # a literal one ends the link's path. decode_uri_component, unlike CGI.unescape, keeps
      # a + that a DOI may contain.
      def self.from_link(link)
        URI.decode_uri_component(link.sub(RESOLVER_LINK, '').split(/[?#]/, 2).first.to_s)
      rescue ArgumentError
        nil
      end
      private_class_method :from_link
    end
  end
end
