# frozen_string_literal: true
module Hyrax
  # Lives in Hyrax's namespace, not the gem's: PresentsAttributes#find_renderer_class
  # resolves `render_as` through Renderers.const_get, so it can only find
  # Hyrax::Renderers::*.
  module Renderers
    # DOI, not Doi: the engine registers `inflect.acronym 'DOI'` so that hyrax/doi/*
    # autoloads as Hyrax::DOI::*, and that makes both Zeitwerk and find_renderer_class's
    # `render_as.camelize` expect DOIAttributeRenderer from this filename.
    class DOIAttributeRenderer < AttributeRenderer
      RESOLVER = 'https://doi.org'

      private

      def li_value(value)
        name = Hyrax::DOI::DOIName.parse(value)
        return ERB::Util.h(value) unless name

        link_to(name, "#{RESOLVER}/#{resolver_path(name)}")
      end

      # A DOI may contain #, ? or %, which would otherwise end or alter the URL's path. It may
      # also have a . or .. segment, which a browser resolves away, even encoded as %2E, so
      # its slashes are encoded then too; doi.org reads %2F as a slash.
      def resolver_path(name)
        parts = name.split('/', -1)
        return ERB::Util.url_encode(name) if parts.intersect?(%w[. ..])

        parts.map { |part| ERB::Util.url_encode(part) }.join('/')
      end
    end
  end
end
