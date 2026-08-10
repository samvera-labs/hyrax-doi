# frozen_string_literal: true
module Hyrax
  module DOI
    class HyraxDOIController < ApplicationController
      before_action :check_deposit_authorization, only: %i[create_draft_doi autofill]

      # Reserves a DOI without submitting the deposit form, so a depositor can embed it in
      # the file they are about to upload.
      def create_draft_doi
        return render_disabled unless Flipflop.enabled?(:doi_minting)

        doi = doi_registrar.mint_draft_doi
        # Recorded before any work exists to hold it, so an abandoned form leaves a row naming
        # the DOI rather than a DOI known only to DataCite.
        identifier_recorder.record_reservation(value: doi)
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

      # Reserving a draft DOI needs deposit rights, not rights over any particular work:
      # there is no work yet when the deposit form asks for one.
      def check_deposit_authorization
        render json: { error: 'Not authorized.' }, status: :forbidden unless current_ability.can_create_any_work?
      end

      def work
        return @work if defined?(@work)

        @work = Hyrax.query_service.find_by(id: params[:id])
      rescue Valkyrie::Persistence::ObjectNotFoundError
        @work = nil
      end

      def doi_registrar
        Hyrax::Identifier::Registrar.for(provider_for_doi.to_sym)
      end

      def identifier_recorder
        Hyrax::DOI::IdentifierRecorder.new(scheme: 'doi', provider: provider_for_doi)
      end

      # The recorder projects the DOI onto the work in memory; saving is what makes it
      # visible to indexing and the show page.
      def record_minted(result)
        identifier_recorder.record_minted(resource: work, value: result.identifier, state: result.state)
        Hyrax.persister.save(resource: work) if work.respond_to?(:doi_value=)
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
