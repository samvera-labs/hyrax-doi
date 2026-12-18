# frozen_string_literal: true
module Hyrax
  module DOI
    class HyraxDOIController < ApplicationController
      before_action :check_deposit_authorization, only: :autofill
      before_action :check_reserve_authorization, only: :create_draft_doi

      # Reserves a DOI without submitting the deposit form, so a depositor can embed it in
      # the file they are about to upload.
      def create_draft_doi
        return render_disabled unless Flipflop.enabled?(:doi_minting)

        doi = doi_registrar.mint_draft_doi
        # Recorded before any work exists to hold it, so an abandoned form leaves a row naming
        # the DOI rather than a DOI known only to DataCite.
        identifier_recorder.record_reservation(value: doi, reserved_by: current_user.user_key,
                                               reserved_for: work&.id&.to_s)
        render json: { doi: }, status: :created
      rescue Hyrax::DOI::DataCiteClient::Error => e
        render json: { error: e.message }, status: :bad_gateway
      end

      def autofill
        render json: { attributes: Hyrax::DOI::DOIResolver.new.attributes_for(params.require(:doi)) },
               status: :ok
      rescue Hyrax::DOI::NotFoundError => e
        render json: { error: e.message }, status: :not_found
      rescue Hyrax::DOI::Error => e
        render json: { error: e.message }, status: :bad_gateway
      end

      private

      # A new deposit has no work to have rights over, so it needs only deposit rights.
      def check_reserve_authorization
        return check_deposit_authorization if params[:work_id].blank?

        check_edit_authorization
        return if performed? || mintable_type?(work)

        render json: { error: 'This work type cannot mint DOIs.' }, status: :unprocessable_entity
      end

      # Without doi_requested_state a work type can hold DOIs but has nowhere to keep the
      # draft status a reservation records, so the reserved DOI could never move on.
      def mintable_type?(work)
        work.respond_to?(:doi_requested_state=) && Hyrax::DOI.config.minting_policy.updatable?(work)
      end

      def check_deposit_authorization
        render json: { error: 'Not authorized.' }, status: :forbidden unless current_ability.can_create_any_work?
      end

      # Answers before the permission check: there is nothing to have permission over, and
      # the client reads every response as JSON.
      def check_edit_authorization
        return render json: { error: "No work found for #{work_id}." }, status: :not_found if work.blank?

        render json: { error: 'Not authorized.' }, status: :forbidden unless current_ability.can?(:edit, work)
      end

      def work
        return @work if defined?(@work)

        @work = work_id.present? ? Hyrax.query_service.find_by(id: work_id) : nil
      rescue Valkyrie::Persistence::ObjectNotFoundError
        @work = nil
      end

      def work_id
        params[:work_id]
      end

      def doi_registrar
        Hyrax::Identifier::Registrar.for(provider_for_doi.to_sym)
      end

      def identifier_recorder
        Hyrax::DOI::IdentifierRecorder.new(scheme: 'doi', provider: provider_for_doi)
      end

      def provider_for_doi
        Hyrax::DOI.config.provider_for('doi') ||
          raise(Hyrax::DOI::Error, 'No provider is configured for the doi scheme.')
      end

      def render_disabled
        render json: { error: I18n.t('errors.doi_minting.disabled') }, status: :service_unavailable
      end
    end
  end
end
