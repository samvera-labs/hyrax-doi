# frozen_string_literal: true
module Hyrax
  module DOI
    # Consulted by the registrar rather than decided inline, so a repository can restrict
    # minting to particular work types -- datasets but not images, say -- without the
    # registrar knowing anything about that choice.
    class MintingPolicy
      # @param work_types [Array<String>, nil] class names allowed to mint; nil allows any
      #   work type that names a registrar
      def initialize(work_types: nil)
        @work_types = work_types
      end

      attr_reader :work_types

      def mintable?(work)
        updatable?(work) && requested?(work)
      end

      ##
      # Whether a DOI this work already holds may be pushed to the provider. Everything
      # mintable? asks except the depositor's intent, which governs creation: a reserved DOI
      # carries no metadata until its work is described, and a repository that excluded this
      # work type from minting still must not have its identifiers touched.
      def updatable?(work)
        registrar?(work) && minting_enabled? && eligible_type?(work)
      end

      private

      # A work names a registrar only when its type defines doi, so this is the signal that
      # it can actually mint. doi_requested_state alone is not: a metadata profile could
      # declare it on a work type without doi.
      def registrar?(work)
        work.try(:doi_registrar).present?
      end

      def minting_enabled?
        Flipflop.enabled?(:doi_minting)
      end

      def eligible_type?(work)
        work_types.nil? || work_types.map(&:to_s).include?(work.class.name)
      end

      # Blank means the depositor asked for no DOI.
      def requested?(work)
        work.try(:doi_requested_state).to_s.in?(DataCiteRegistrar::STATES)
      end
    end
  end
end
