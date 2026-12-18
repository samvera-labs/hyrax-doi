# frozen_string_literal: true
module Hyrax
  module DOI
    # Keeps DataCite's copy of a work's metadata current, and mints a DOI when a saved work
    # asks for one it does not have yet.
    class PublisherListener
      # @param event [Dry::Events::Event]
      def on_object_metadata_updated(event)
        sync(event[:object])
      end

      # Embargo and lease release change permissions without saving metadata, so they
      # publish this and never object.metadata.updated. A work whose intent is findable
      # sits at registered while private; without this it would stay there after release.
      #
      # @param event [Dry::Events::Event]
      def on_object_acl_updated(event)
        return unless event[:result] == :success

        sync(event[:acl].resource)
      end

      private

      # Two reasons to sync: the work holds an identifier we minted and its metadata may have
      # changed, or the depositor asked for a DOI it does not have yet. An externally supplied
      # DOI belongs to whoever issued it, so it is recorded and never pushed.
      def sync(object)
        return unless object.try(:doi_enabled?)

        record = Hyrax::DOI::PersistentIdentifier.claim_for(object)
        return record_external(object) if record.nil? && object.try(:held_dois).present?
        return unless record&.minted? || awaiting_first_mint?(object, record)

        Hyrax::DOI::SyncDOIJob.perform_later(object.id.to_s)
      end

      # Choosing a status on the deposit form is the depositor asking for a DOI, so saving has
      # to act on it -- this is the explicit request, not minting as a side effect of an
      # ordinary edit. Asks the policy, so a work type the operator excluded still mints
      # nothing.
      def awaiting_first_mint?(object, record)
        record.nil? && Hyrax::DOI.config.minting_policy.mintable?(object)
      end

      # Skips one already recorded, which belongs to another work.
      def record_external(object)
        value = object.held_dois.first
        provider = Hyrax::DOI.config.provider_for('doi')
        return if provider.nil? || Hyrax::DOI::PersistentIdentifier.with_scheme('doi').with_value(value).exists?

        Hyrax::DOI::IdentifierRecorder.new(scheme: 'doi', provider:).record_external(resource: object, value:)
      rescue Hyrax::DOI::IdentifierRecorder::Conflict
        # Another work recorded it after the check above: already recorded, so skipped too.
        nil
      end
    end
  end
end
