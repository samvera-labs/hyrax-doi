# frozen_string_literal: true
module Hyrax
  module DOI
    # `doi_requested_state` is the depositor's intent -- what state the DOI should reach
    # once the work is public -- not the state DataCite currently reports. Observed state
    # lives on the PersistentIdentifier record, because it is provider-specific: DataCite's
    # draft/registered/findable and EZID's reserved/public/unavailable do not share a
    # vocabulary. Blank means do not mint. The host defines the property, as it does `doi`.
    module DataCiteDOIBehavior
      def doi_registrar
        doi_enabled? ? 'datacite' : nil
      end
    end
  end
end
