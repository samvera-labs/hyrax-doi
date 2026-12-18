# frozen_string_literal: true
module Hyrax
  module DOI
    # Mints or updates the DOI of one work and records the outcome, so the sync job cannot
    # mint without recording.
    class WorkRegistration
      include Hyrax::Lockable

      NOT_OURS = 'This DOI was not minted by this repository for this work, or is reserved by someone else, ' \
                 'so its metadata cannot be updated from here.'

      # @param resource_id [String]
      def initialize(resource_id)
        @resource_id = resource_id.to_s
      end

      # The work and its record are read inside the lock: whoever held it before us may have
      # just minted.
      #
      # @return [Hyrax::DOI::RegistrationResult]
      # @raise [Valkyrie::Persistence::ObjectNotFoundError]
      def call
        WorkLock.hold(resource_id) do
          @work = find_work
          @record = PersistentIdentifier.claim_for(work)

          if issued_elsewhere?
            RegistrationResult.new(errors: [NOT_OURS])
          elsif record.nil? && !Hyrax::DOI.config.minting_policy.mintable?(work)
            RegistrationResult.new
          else
            register
          end
        end
      end

      private

      attr_reader :resource_id, :work, :record

      def find_work
        Hyrax.query_service.find_by(id: resource_id)
      end

      def issued_elsewhere?
        return !record.minted? if record

        work.try(:held_dois).present?
      end

      def register
        # Recorded the moment it exists, because submitting its metadata can still fail.
        result = normalize(registrar.register!(object: work) { |doi| remember(doi, state: 'draft') })
        record_outcome(result)
        save_doi
        result
      end

      # Hyrax asks only that a registrar return something with an identifier.
      def normalize(result)
        return result if result.respond_to?(:success?)

        RegistrationResult.new(identifier: result.try(:identifier), changed: result.present?)
      end

      def record_outcome(result)
        if result.failure?
          # A registrar may create a DOI and fail without yielding it; kept, or the next save mints another.
          remember(result.identifier, state: result.state) if record.nil? && result.identifier.present?
          record&.record_sync(state: result.state, error: result.error_message)
          Hyrax.logger.error("DOI registration failed for #{resource_id}: #{result.error_message}")
        elsif result.identifier.present?
          remember(result.identifier, state: result.state)
          record.record_sync(state: result.state) if result.changed?
        end
      end

      def remember(doi, state:)
        @record = IdentifierRecorder.new(scheme: 'doi', provider:).record_minted(resource: work, value: doi, state:)
      end

      # Indexes directly because publishing object.metadata.updated would start another sync.
      def save_doi
        return if record.nil? || !work.respond_to?(:doi_value=)

        current = find_work
        current = add_doi_to_work if current.held_dois.empty?
        Hyrax.index_adapter.save(resource: current)
      end

      # Works from a fresh copy, so an edit saved while the provider was responding is kept.
      # That includes a DOI the depositor put there. Takes the lock Hyrax holds while it
      # attaches files, so neither save undoes the other.
      def add_doi_to_work
        acquire_lock_for(work.id, retry_count: WorkLock::ATTEMPTS) do
          current = find_work
          next current if current.held_dois.any?

          current.doi_value = [record.value, *current.doi_value]
          Hyrax.persister.save(resource: current)
        end
      end

      # A record's own provider wins, so a work minted through a second provider goes back
      # to that one rather than the configured default.
      def provider
        record&.provider || Hyrax::DOI.config.provider_for('doi') ||
          raise(Hyrax::DOI::Error, 'No provider is configured for the doi scheme.')
      end

      def registrar
        Hyrax::Identifier::Registrar.for(provider.to_sym)
      end
    end
  end
end
