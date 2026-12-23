# frozen_string_literal: true
module Hyrax
  module DOI
    module Indexers
      # Hyrax includes a work type's schema indexing in that type's own indexer class, below
      # anything prepended onto a shared base class, so it would write doi_ssim and doi_tesim
      # from the property's raw text after the gem had written the DOIs. Prepending onto the
      # work type's own indexer, as Hyrax looks it up, makes the gem write last.
      module IndexerLookup
        def for(resource:)
          super.tap do |indexer|
            next unless resource.respond_to?(:doi_enabled?)

            klass = indexer.class
            mixin = Hyrax::DOI::Indexers::DOIIndexer
            klass.prepend(mixin) unless klass.ancestors.take_while { |ancestor| ancestor != klass }.include?(mixin)
          end
        end
      end
    end
  end
end
