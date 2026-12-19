# frozen_string_literal: true
module Hyrax
  module DOI
    module SolrDocument
      module DataCiteDOIBehavior
        extend ActiveSupport::Concern

        included do
          attribute :doi_requested_state, ::SolrDocument::Solr::String, "doi_requested_state_ssi" unless method_defined?(:doi_requested_state)
        end
      end
    end
  end
end
