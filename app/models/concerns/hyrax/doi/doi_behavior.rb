# frozen_string_literal: true
module Hyrax
  module DOI
    # The engine includes this in Hyrax::Work, so every work type has these methods. Only a
    # work type that defines a `doi` property, in its metadata profile or schema, takes part:
    # on any other they read nothing and write nothing.
    module DOIBehavior
      # Asks the instance rather than its class: under flexible metadata the profile puts
      # properties on the instance's singleton class.
      def doi_enabled?
        respond_to?(:doi) && respond_to?(:doi=)
      end

      # Always an array, since the host's own declaration decides the type and may hold a
      # single value.
      def doi_value
        doi_enabled? ? Array.wrap(doi) : []
      end

      # Only these are DOIs; the property may also hold a URL form or a mistyped value.
      def held_dois
        doi_value.filter_map { |value| Hyrax::DOI::DOIName.parse(value) }
      end

      # The DOI to register or update: one we minted, over one issued elsewhere.
      def current_doi
        doi_record&.value || held_dois.first
      end

      # Callers pass an array, since the PersistentIdentifier record is the source of truth
      # and a resource may hold several identifiers. Where the host declared doi to hold one
      # value and reject an array, write the first value rather than letting the type error
      # fail the sync.
      def doi_value=(value)
        return unless doi_enabled?

        self.doi = value
      rescue Dry::Types::CoercionError
        self.doi = Array.wrap(value).first
      end

      def persistent_identifiers
        return Hyrax::DOI::PersistentIdentifier.none if id.blank?

        Hyrax::DOI::PersistentIdentifier.for_resource(id)
      end

      def doi_record
        return nil if id.blank?

        Hyrax::DOI::PersistentIdentifier.held_by(self)
      end

      # What the provider last reported, as distinct from doi_requested_state, which
      # is the depositor's intent. The two legitimately differ: a work intended to be
      # findable stays registered while it is private.
      def doi_state
        doi_record&.state
      end

      # Override to name the registrar this class mints with.
      def doi_registrar
        nil
      end

      # Override to pass options to the registrar.
      def doi_registrar_opts
        {}
      end
    end
  end
end
