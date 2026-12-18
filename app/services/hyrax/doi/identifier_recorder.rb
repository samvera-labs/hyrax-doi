# frozen_string_literal: true
module Hyrax
  module DOI
    # Writes PersistentIdentifier rows, which are the source of truth for what a resource's
    # identifiers are and what the provider last reported about them. The resource's own DOI
    # attribute is a projection kept in step here.
    #
    # Separate from the registrar because recording is not minting: a DOI a depositor pasted
    # in was minted by someone else and must be recorded without any provider call.
    class IdentifierRecorder
      # Raised rather than moving an identifier to another work or rewriting who minted it.
      class Conflict < Hyrax::DOI::Error; end

      def initialize(scheme:, provider:)
        @scheme = scheme.to_s
        @provider = provider.to_s
      end

      attr_reader :scheme, :provider

      ##
      # An identifier this repository created, so it may be updated at the provider.
      #
      # @param state [String, nil] provider vocabulary, stored verbatim
      # @return [Hyrax::DOI::PersistentIdentifier]
      def record_minted(resource:, value:, state: nil)
        write(resource:, value:, origin: PersistentIdentifier::MINTED, state:)
      end

      ##
      # An identifier someone else created. Carries no state: what a DOI we did not mint is
      # doing at its provider is not ours to track, and never ours to change.
      #
      # @return [Hyrax::DOI::PersistentIdentifier]
      def record_external(resource:, value:)
        write(resource:, value:, origin: PersistentIdentifier::EXTERNAL, state: nil)
      end

      ##
      # A draft reserved from the deposit form, before the work it belongs to exists. Left
      # unattached until a save claims it, so an abandoned form leaves a record of it
      # rather than an orphan known only to DataCite.
      #
      # @param reserved_by [String] user key of whoever reserved it
      # @param reserved_for [String, nil] id of the work being edited, when there is one
      # @return [Hyrax::DOI::PersistentIdentifier]
      def record_reservation(value:, reserved_by:, reserved_for: nil, state: 'draft')
        write(resource: nil, value:, origin: PersistentIdentifier::MINTED, state:,
              reservation: { reserved_by:, reserved_for: })
      end

      private

      # Found by value rather than by resource: the same identifier may arrive first as an
      # unattached reservation and again once the work exists, and it is one identifier
      # either way. The unique index is on (scheme, provider, lower(value)). Locked, so of
      # two works recording it at once, the second waits and then finds it taken.
      def write(resource:, value:, origin:, state:, reservation: nil)
        value = stored_form(value)
        retried = false
        begin
          write_locked(resource:, value:, origin:, state:, reservation:)
        rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid => e
          # Another save inserted it after we looked. Looking again finds that row, locked,
          # and puts it through the same checks.
          raise if retried || !duplicate?(e)

          retried = true
          retry
        end
      end

      def write_locked(resource:, value:, origin:, state:, reservation:)
        PersistentIdentifier.transaction(requires_new: true) do
          record = locked_row(value) || PersistentIdentifier.new(scheme:, provider:, value:)
          refuse_conflict(record, resource:, origin:) if record.persisted?
          # A reservation is always a DOI the provider has just issued, so one already recorded
          # would be taken from whoever holds it.
          raise Conflict, "#{value} is already recorded" if reservation && record.persisted?

          fill(record, origin:, state:, reservation:)
          attach(record, resource)
          record.save!
          project_onto(resource, record)
          record
        end
      end

      def duplicate?(error)
        error.is_a?(ActiveRecord::RecordNotUnique) || error.record.errors.of_kind?(:value, :taken)
      end

      def locked_row(value)
        PersistentIdentifier.where(scheme:, provider:).with_value(value).lock.first
      end

      def fill(record, origin:, state:, reservation:)
        record.assign_attributes(reservation) if reservation
        record.origin = origin
        record.state = state if state
        record.primary = true if record.new_record?
        record.minted_at ||= Time.current if origin == PersistentIdentifier::MINTED
      end

      # A work finds its DOIs by their bare form, so one written as a link or with doi: is
      # stored bare, and text that is not a DOI would never be found.
      def stored_form(value)
        return value.to_s unless scheme == 'doi'

        Hyrax::DOI::DOIName.parse(value) || raise(ArgumentError, "#{value.inspect} is not a DOI")
      end

      def refuse_conflict(record, resource:, origin:)
        raise Conflict, "#{record.value} is recorded as #{record.origin}, not #{origin}" unless record.origin == origin

        owner = resource&.id.to_s
        return if owner.blank? || record.resource_id == owner
        raise Conflict, "#{record.value} is recorded for another work" if record.resource_id.present?
        return unless reservation?(record)

        # The rule a save follows to claim a reservation, so recording one cannot take it from
        # whoever made it.
        return if PersistentIdentifier.reserved_for_use_by(resource).exists?(record.id)

        raise Conflict, "#{record.value} is reserved by someone else"
      end

      def reservation?(record)
        record.reserved_by.present? || record.reserved_for.present?
      end

      def attach(record, resource)
        return if resource.blank? || resource.id.blank?

        record.resource_id = resource.id.to_s
        record.resource_type = resource.class.name
      end

      # Keeps the resource's DOI attribute in step so indexing and the show page see the
      # identifier without querying this table. Only for the doi scheme -- a RAiD or an ORCID
      # has no such attribute to project onto.
      def project_onto(resource, record)
        return unless scheme == 'doi'
        return unless resource.respond_to?(:doi_value=)
        return unless record.primary?
        return if resource.held_dois.any? { |doi| doi.casecmp?(record.value) }

        resource.doi_value = [record.value, *resource.doi_value]
      end
    end
  end
end
