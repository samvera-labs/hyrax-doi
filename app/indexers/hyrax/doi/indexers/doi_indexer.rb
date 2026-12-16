# frozen_string_literal: true
module Hyrax
  module DOI
    module Indexers
      # Uses ||= so it is a no-op where a metadata profile or YAML schema already
      # supplies these keys, and fills them in where it does not -- the attribute may
      # be declared on the class alone, which no schema loader knows about.
      module DOIIndexer
        def to_solr(*args)
          super.tap do |document|
            next document unless resource.respond_to?(:doi_value)

            document['doi_ssim'] ||= resource.held_dois
            document['doi_tesim'] ||= resource.held_dois
            document['doi_status_when_public_ssi'] ||= resource.try(:doi_status_when_public)
            document['doi_state_ssi'] ||= resource.doi_state || recorded_state
          end
        end

        private

        # A reserved DOI is attached to its work only after the first save is indexed, and
        # one reserved by someone else never is. Both are drafts, and their links are dead.
        def recorded_state
          Hyrax::DOI::PersistentIdentifier.with_scheme('doi')
                                          .where(value: resource.held_dois).where.not(state: nil).pick(:state)
        end
      end
    end
  end
end
