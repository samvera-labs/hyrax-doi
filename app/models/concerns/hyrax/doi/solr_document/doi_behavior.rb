# frozen_string_literal: true
module Hyrax
  module DOI
    module SolrDocument
      module DOIBehavior
        extend ActiveSupport::Concern

        # The gem includes this after the application's class body has run, and Blacklight
        # defines each attribute on the class itself, so a reader the application already
        # has would otherwise be replaced.
        included do
          # Keys must match what the indexer and config/metadata/doi.yaml write.
          attribute :doi, ::SolrDocument::Solr::Array, 'doi_ssim' unless method_defined?(:doi)

          # What the provider last reported, as distinct from the depositor's intent.
          attribute :doi_state, ::SolrDocument::Solr::String, 'doi_state_ssi' unless method_defined?(:doi_state)
        end
      end
    end
  end
end
