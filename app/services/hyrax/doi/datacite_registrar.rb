# frozen_string_literal: true
module Hyrax
  module DOI
    class DataCiteRegistrar < Hyrax::Identifier::Registrar
      STATES = %w[draft registered findable].freeze

      # DataCite state transitions are one-way past draft: a registered or findable DOI is
      # a public promise that the identifier resolves, so it can be hidden but never
      # withdrawn or demoted. Given what DataCite currently reports for a work, these are
      # the intents a depositor can no longer choose.
      def self.state_unreachable?(state, from:)
        return false if from.blank?

        case state.presence
        when nil then true
        when 'draft' then from != 'draft'
        else false
        end
      end

      attr_reader :credentials

      # Credentials are per instance, never class-level: a Sidekiq process runs several
      # threads at once, and process-wide state would let one thread's credentials replace
      # another's mid-flight.
      def initialize(builder: nil, credentials: nil)
        @credentials = credentials || Hyrax::DOI.credentials_for('datacite')
        super(builder: builder || Hyrax::Identifier::Builder.new(prefix: @credentials.prefix))
      end

      # Checks in this order so an outage, a bad password and a wrong prefix each produce
      # their own message: an operator can act on the difference.
      def ping
        return PingResult.new(success: false, message: 'DataCite credentials are incomplete.') unless credentials.complete?

        reachable = client.heartbeat
        return reachable if reachable.failure?

        accepted = client.verify_credentials
        return accepted if accepted.failure?

        client.verify_prefix
      end

      ##
      # @yieldparam doi [String] a newly created DOI, before its metadata is submitted
      # @return [Hyrax::DOI::RegistrationResult]
      def register!(object: work, &on_mint)
        doi = current_doi(object)
        return RegistrationResult.new(identifier: doi) unless register?(object)

        serializer = DataCiteSerializer.new(object, url: work_url(object))
        missing = serializer.missing_required if requires_metadata?(object)
        return recorded(object, incomplete(object, doi, missing), on_mint) if missing.present?

        doi ||= mint_draft_doi.tap { |minted| on_mint ? yield(minted) : record_state(object, minted, 'draft') }
        recorded(object, submit_to_datacite(object, doi, serializer), on_mint)
      rescue Hyrax::DOI::DataCiteClient::Error => e
        RegistrationResult.new(identifier: doi, errors: [e.message], response: e.errors)
                          .tap { |result| result.transient = e.transient? }
      end

      def mint_draft_doi
        client.create_draft_doi
      end

      private

      # Creating a DOI asks the policy for permission; describing one the work already holds
      # only asks whether we may touch it. See MintingPolicy#updatable?.
      def register?(work)
        policy = Hyrax::DOI.config.minting_policy
        return minted_here?(work) && policy.updatable?(work) if current_doi(work).present?

        policy.mintable?(work)
      end

      # A DOI issued elsewhere belongs to whoever issued it, so it is never described from
      # here. Hyrax's identifier dispatcher calls register! directly, so this cannot be left
      # to the sync job.
      def minted_here?(work)
        !work.respond_to?(:doi_record) || work.doi_record&.minted?
      end

      # Hyrax's identifier dispatcher passes no block and keeps only the identifier, so the
      # registrar keeps the record itself: with none, a new DOI would read as issued elsewhere
      # and never be updated again, and with a stale state it would be shown and indexed wrongly.
      def recorded(work, result, on_mint)
        record_state(work, result.identifier, result.state) if on_mint.nil? && result.changed? && result.state.present?
        result
      end

      def record_state(work, doi, state)
        IdentifierRecorder.new(scheme: 'doi', provider: 'datacite').record_minted(resource: work, value: doi, state:)
      end

      def incomplete(work, doi, missing)
        missing_fields = "DataCite requires #{missing.join(', ')}"
        RegistrationResult.from_response(hide_if_findable(work, doi), identifier: doi, errors: [missing_fields])
      end

      # Hiding sends no metadata, so DataCite keeps what it has, and a work that is no longer
      # public stops being listed even while its metadata is incomplete.
      def hide_if_findable(work, doi)
        return if doi.blank? || open?(work)
        return unless client.get_doi(doi)&.state == 'findable'

        client.put_doi(doi, attributes: {}, event: DataCiteClient::EVENTS[:hide])
      end

      def current_doi(work)
        work.respond_to?(:current_doi) ? work.current_doi : Array(work.try(:doi)).first
      end

      def public?(work)
        work.visibility == Hydra::AccessControls::AccessRight::VISIBILITY_TEXT_VALUE_PUBLIC
      end

      def open?(work)
        public?(work) && !ApprovalStatus.new(work).awaiting?
      end

      def client
        @client ||= DataCiteClient.new(**credentials.to_h.slice(:username, :password, :prefix), mode: credentials.mode)
      end

      def submit_to_datacite(work, doi, serializer)
        record = client.put_doi(doi, attributes: serializer.to_attributes, event: event_for(work, doi))
        RegistrationResult.from_response(record, identifier: doi)
      end

      # Chosen from the state DataCite reports, because it silently ignores an event the
      # current state does not allow: `hide` does nothing to a draft, and `register` does
      # nothing to a findable DOI.
      #
      # @return [String, nil] nil when the DOI is already where it belongs
      def event_for(work, doi)
        open = open?(work)
        return if open && !requires_metadata?(work)

        findable = open && work.try(:doi_requested_state) == 'findable'
        case client.get_doi(doi)&.state
        when 'findable' then findable ? nil : DataCiteClient::EVENTS[:hide]
        when 'registered' then findable ? DataCiteClient::EVENTS[:publish] : nil
        else event_for_draft(work, findable)
        end
      end

      # Nothing moves a DOI back to draft, so it stays one until the work is approved.
      def event_for_draft(work, findable)
        return DataCiteClient::EVENTS[:publish] if findable
        return if !requires_metadata?(work) || ApprovalStatus.new(work).awaiting?

        DataCiteClient::EVENTS[:register]
      end

      # Draft DOIs need no metadata; the other two states do.
      def requires_metadata?(work)
        work.try(:doi_requested_state).in?(%w[registered findable])
      end

      # NOTE: default_url_options[:host] must be set for this method to work
      def work_url(work)
        Rails.application.routes.url_helpers.polymorphic_url(work)
      end
    end
  end
end
