# frozen_string_literal: true
module Hyrax
  module DOI
    module Indexers
      # Writes the DOI fields for a work type that defines doi. Where the host's profile or
      # schema also indexes doi to one of these keys, Hyrax's schema indexer runs after this
      # one and writes it from the property itself.
      module DOIIndexer
        def to_solr(*args)
          super.tap do |document|
            next document unless resource.try(:doi_enabled?)

            document['doi_ssim'] = resource.held_dois
            document['doi_tesim'] = resource.held_dois
            document['doi_requested_state_ssi'] = resource.try(:doi_requested_state)
            document['doi_state_ssi'] = resource.doi_state || recorded_state
          end
        end

        private

        # A reserved DOI is attached to its work only after the first save is indexed, and
        # one reserved by someone else never is. Both are drafts, and their links are dead.
        def recorded_state
          Hyrax::DOI::PersistentIdentifier.with_scheme('doi')
                                          .with_value(resource.held_dois).where.not(state: nil).pick(:state)
        end
      end
    end
  end
end
