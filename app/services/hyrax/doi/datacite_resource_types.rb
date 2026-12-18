# frozen_string_literal: true
module Hyrax
  module DOI
    # DataCite accepts only its own list of general resource types.
    module DataCiteResourceTypes
      # DataCite Metadata Schema 4.7, as published in
      # https://schema.datacite.org/meta/kernel-4/include/datacite-resourceType-v4.xsd
      GENERAL = %w[
        Audiovisual Award Book BookChapter Collection ComputationalNotebook ConferencePaper
        ConferenceProceeding DataPaper Dataset Dissertation Event Image Instrument
        InteractiveResource Journal JournalArticle Model OutputManagementPlan PeerReview
        PhysicalObject Poster Preprint Presentation Project Report Service Software Sound
        Standard StudyRegistration Text Workflow Other
      ].freeze

      # @return [Hash] DataCite's `types`: a listed value as its general type, matched
      #   regardless of case and spacing; anything else as Other, with the value alongside
      def self.types_for(value)
        return {} if value.blank?

        general = GENERAL.find { |type| type.casecmp?(value.to_s.gsub(/[[:space:]]+/, '')) } || 'Other'
        { resourceTypeGeneral: general, resourceType: (value.to_s unless value == general) }.compact
      end
    end
  end
end
