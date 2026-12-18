# frozen_string_literal: true
module Hyrax
  module DOI
    # One row per identifier per resource, rather than one identifier held in an attribute
    # on the resource: a work may carry several at once -- a DOI and a RAiD, say -- and
    # each has its own state and sync history. The resource's `doi` attribute is a
    # projection of the primary row, kept for indexing and display.
    #
    # See the migration template for why individual columns are shaped as they are.
    #
    # ActiveRecord::Base, not ApplicationRecord: that class belongs to the host application
    # and a gem cannot count on it existing, let alone on inheriting its connection.
    class PersistentIdentifier < ActiveRecord::Base # rubocop:disable Rails/ApplicationRecord
      self.table_name = 'hyrax_doi_persistent_identifiers'

      MINTED = 'minted'
      EXTERNAL = 'external'
      ORIGINS = [MINTED, EXTERNAL].freeze

      validates :scheme, :provider, :value, :origin, presence: true
      validates :origin, inclusion: { in: ORIGINS }
      validates :value, uniqueness: { scope: %i[scheme provider], case_sensitive: false }

      scope :for_resource, ->(id) { where(resource_id: id.to_s) }
      scope :with_scheme, ->(scheme) { where(scheme: scheme.to_s) }
      scope :minted, -> { where(origin: MINTED) }
      scope :external, -> { where(origin: EXTERNAL) }
      scope :unattached, -> { where(resource_id: nil) }
      # DOIs are case-insensitive, so the same one may arrive capitalized differently.
      scope :with_value, ->(values) { where(arel_table[:value].lower.in(Array.wrap(values).map { |v| v.to_s.downcase })) }
      # A new deposit matches on its depositor, who is still the person depositing when the
      # first save is announced, even for a deposit made on someone's behalf.
      scope :reserved_for_use_by, lambda { |resource|
        by_depositor = resource.depositor.present? ? where(reserved_for: nil, reserved_by: resource.depositor) : none
        unattached.where(reserved_for: resource.id.to_s).or(unattached.merge(by_depositor))
      }

      def self.primary_for(resource_id:, scheme:)
        for_resource(resource_id).with_scheme(scheme).order(primary: :desc, created_at: :asc).first
      end

      ##
      # The record of the DOI a resource holds now, which may not be the one it was minted
      # with: a depositor can replace it.
      #
      # @return [PersistentIdentifier, nil] nil when the resource holds a DOI we have no
      #   record of, or no DOI and none was ever minted for it
      def self.held_by(resource)
        id = resource.id.to_s
        return primary_for(resource_id: id, scheme: 'doi') unless resource.respond_to?(:held_dois)

        dois = resource.held_dois
        return minted.primary_for(resource_id: id, scheme: 'doi') if dois.empty?

        for_resource(id).with_scheme('doi').with_value(dois)
                        .min_by { |record| [record.minted? ? 0 : 1, record.primary? ? 0 : 1, record.created_at] }
      end

      ##
      # As held_by, first attaching a reserved DOI the resource is entitled to.
      def self.claim_for(resource)
        dois = resource.try(:held_dois)
        return held_by(resource) if dois.blank?

        # Locked and checked again, so of two saves that find the reservation at once, the
        # second waits and then sees it taken.
        transaction do
          reserved = reserved_for_use_by(resource).with_scheme('doi').with_value(dois).lock.first
          next if reserved.nil? || reserved.resource_id.present?

          reserved.update!(resource_id: resource.id.to_s, resource_type: resource.class.name)
        end
        held_by(resource)
      end

      ##
      # A DOI pasted in during autofill belongs to someone else, so it must never be
      # updated or deleted at the provider.
      def minted?
        origin == MINTED
      end

      def external?
        origin == EXTERNAL
      end

      ##
      # @param state [String, nil] provider vocabulary, stored verbatim
      def record_sync(state: nil, error: nil)
        assign_attributes(state:) if state
        if error
          update!(last_error: error)
        else
          update!(last_synced_at: Time.current, last_error: nil)
        end
      end
    end
  end
end
