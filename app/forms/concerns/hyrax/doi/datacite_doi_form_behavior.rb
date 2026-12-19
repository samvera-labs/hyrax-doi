# frozen_string_literal: true
module Hyrax
  module DOI
    # The DOI tab renders the status radios itself, so like the DOI field this stays out of
    # the generic field list while the form still needs to read and write it.
    module DataCiteDOIFormBehavior
      extend ActiveSupport::Concern

      included do
        property :doi_requested_state,
                 virtual: true,
                 default: ->(*) { model.try(:doi_requested_state) }
      end

      def sync(*args)
        resource = super
        model.doi_requested_state = doi_requested_state.presence if model.respond_to?(:doi_requested_state=)
        resource
      end

      private

      # Only the minting mode asks for a status. Recording an existing DOI or choosing no
      # DOI leaves it blank, which is what tells the policy not to mint. With minting
      # switched off the form offers no mint mode, so nothing was chosen.
      def reconcile_doi_mode(params)
        params = keep_reachable_status(super)
        mode = doi_param(params, :doi_mode)
        return params unless mode.in?(DOIFormBehavior::MODES) && mode != 'mint'
        return params unless Flipflop.enabled?(:doi_minting) && model.try(:doi_state).blank?

        params[doi_param_key(params, :doi_requested_state)] = ''
        params
      end

      # A DOI past draft cannot go back. Taking away the status of one would stop it being
      # published again after its work is next made private, so a status it can no longer
      # reach is ignored rather than saved.
      def keep_reachable_status(params)
        key = doi_param_key(params, :doi_requested_state)
        return params unless params.key?(key)
        return params unless DataCiteRegistrar.state_unreachable?(params[key], from: model.try(:doi_state))

        params.delete(key)
        params
      end
    end
  end
end
