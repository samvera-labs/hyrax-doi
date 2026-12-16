# frozen_string_literal: true
module Hyrax
  module DOI
    # Pushes a work's current metadata to the provider holding its DOI, and mints one for a
    # work whose depositor asked for a DOI it does not have yet.
    class SyncDOIJob < ApplicationJob
      class TemporaryFailure < Hyrax::DOI::Error; end

      queue_as Hyrax.config.ingest_queue_name

      # A lambda because Rails renamed the equivalent named wait between the versions we
      # support.
      retry_on(TemporaryFailure, Hyrax::LockManager::UnableToAcquireLockError, ConnectionPool::TimeoutError,
               wait: ->(executions) { (executions**4) + 2 }, attempts: 5) do |job, error|
        Hyrax.logger.error("Gave up syncing the DOI of #{job.arguments.first}: #{error.message}")
      end

      # Takes an id rather than the work: the queue may hold this for a while, and the
      # metadata to send is whatever is true when the job runs, not when it was enqueued.
      #
      # @param resource_id [String]
      def perform(resource_id)
        result = Hyrax::DOI::WorkRegistration.new(resource_id).call
        raise TemporaryFailure, result.error_message if result.try(:transient?)
      rescue Valkyrie::Persistence::ObjectNotFoundError
        # The work was deleted between enqueue and run. The identifier outlives it by
        # design -- a DOI is a permanent promise -- so this is not a failure.
        nil
      end
    end
  end
end
