# frozen_string_literal: true
module Hyrax
  module DOI
    module AttributesHelper
      # A draft DOI does not resolve, so its link would be dead. Checked here because Hyrax
      # passes the renderer the field's configured options, never the DOI's state.
      def field_visible?(view_options, presenter)
        return false if view_options[:render_as].to_s == 'doi' && presenter.solr_document['doi_state_ssi'] == 'draft'

        super
      end
    end
  end
end
