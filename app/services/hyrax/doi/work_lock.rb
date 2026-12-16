# frozen_string_literal: true
require 'redlock'

module Hyrax
  module DOI
    # Lets one process at a time mint or update a given work's DOI.
    #
    # Not Hyrax::LockManager, which keeps a Redis connection for as long as the lock is held
    # or waited for. The pool is small and shared, and a DataCite exchange can take most of a
    # minute. This borrows a connection only to take the lock and to release it.
    class WorkLock
      # Longer than the three requests a registration can make, each with its own timeout.
      TTL = 120_000
      ATTEMPTS = 25
      WAIT = 0.2

      class << self
        # @raise [Hyrax::LockManager::UnableToAcquireLockError] after about five seconds
        def hold(resource_id)
          lock = acquire("hyrax-doi-#{resource_id}")
          begin
            yield
          ensure
            redlock { |client| client.unlock(lock) }
          end
        end

        private

        def acquire(key)
          ATTEMPTS.times do |attempt|
            sleep(WAIT) if attempt.positive?
            lock = redlock { |client| client.lock(key, TTL, retry_count: 0) }
            return lock if lock
          end
          raise Hyrax::LockManager::UnableToAcquireLockError
        end

        def redlock
          (Hyrax.config.redis_connection || Redis.new).then { |redis| yield Redlock::Client.new([redis]) }
        end
      end
    end
  end
end
