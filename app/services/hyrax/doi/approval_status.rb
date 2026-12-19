# frozen_string_literal: true
module Hyrax
  module DOI
    class ApprovalStatus
      def initialize(work)
        @work = work
      end

      # A deposit enters review in two steps: the workflow moves first, and the work is saved
      # as inactive after it. Hyrax announces a permission change between the two, so the
      # work's own state alone would let a sync publish a DOI that nobody has approved.
      def awaiting?
        inactive? || held_by_workflow?
      end

      private

      attr_reader :work

      def inactive?
        work.respond_to?(:state) && Hyrax::ResourceStatus.inactive?(resource: work)
      end

      def held_by_workflow?
        state = Sipity::Entity.where(proxy_for_global_id: Hyrax::GlobalID(work).to_s).pick(:workflow_state_id)
        return false if state.nil?

        services = Sipity::Method.joins(:workflow_action)
                                 .where(sipity_workflow_actions: { resulting_workflow_state_id: state })
                                 .pluck(:service_name)
        services.include?('Hyrax::Workflow::DeactivateObject') && services.exclude?('Hyrax::Workflow::ActivateObject')
      end
    end
  end
end
