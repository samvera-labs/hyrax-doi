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
      def register!(object: work)
        doi = current_doi(object)
        return RegistrationResult.new(identifier: doi) unless register?(object)

        serializer = DataCiteSerializer.new(object, url: work_url(object))
        missing = serializer.missing_required if requires_metadata?(object)
        if missing.present?
          return RegistrationResult.new(identifier: doi,
                                        errors: ["DataCite requires #{missing.join(', ')}"])
        end

        doi ||= mint_draft_doi.tap { |minted| yield minted if block_given? }
        submit_to_datacite(object, doi, serializer)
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
        return policy.updatable?(work) if current_doi(work).present?

        policy.mintable?(work)
      end

      def current_doi(work)
        work.respond_to?(:current_doi) ? work.current_doi : Array(work.try(:doi)).first
      end

      def public?(work)
        work.visibility == Hydra::AccessControls::AccessRight::VISIBILITY_TEXT_VALUE_PUBLIC
      end

      def awaiting_approval?(work)
        ApprovalStatus.new(work).awaiting?
      end

      def open?(work)
        public?(work) && !awaiting_approval?(work)
      end

      def client
        @client ||= Hyrax::DOI::DataCiteClient.new(username: credentials.username,
                                                   password: credentials.password,
                                                   prefix: credentials.prefix,
                                                   mode: credentials.mode)
      end

      def submit_to_datacite(work, doi, serializer)
        record = client.put_doi(doi, attributes: serializer.to_attributes, event: event_for(work, doi))
        RegistrationResult.new(identifier: record.doi || doi, state: record.state,
                               changed: true, response: record.attributes)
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
        return if !requires_metadata?(work) || awaiting_approval?(work)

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
