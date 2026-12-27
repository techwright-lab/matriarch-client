# frozen_string_literal: true

require "active_job"
require "active_record"
require "rails"
require "securerandom"

require_relative "version"
require_relative "errors"
require_relative "configuration"
require_relative "connection"
require_relative "railtie"

# Sends the customers, events and alerts of a Rails product to the customer hub.
#
# A call from product code only enqueues a job, after the open transaction commits.
# It returns nil and raises nothing: a fault goes to Rails.error.
module Matriarch
  SOURCE = "matriarch-client"

  autoload :Snapshot, "matriarch/snapshot"
  autoload :Job, "matriarch/job"
  autoload :SyncJob, "matriarch/sync_job"
  autoload :DeleteJob, "matriarch/delete_job"
  autoload :EventJob, "matriarch/event_job"
  autoload :AlertJob, "matriarch/alert_job"
  autoload :FullSyncJob, "matriarch/full_sync_job"

  class << self
    def config
      @config ||= Configuration.new
    end

    def configure
      yield config
    end

    # Sends the snapshot of a customer. Many calls in a short time send one.
    def sync(customer)
      safely do
        id = customer.id
        after_commit do
          once(SyncJob.pending_key(id), SyncJob::PENDING) { enqueue(SyncJob.new(id), wait: SyncJob::WAIT) }
        end
      end
    end

    # Deletes a customer from the hub, by the external_id of its snapshot.
    def delete(external_id)
      safely do
        id = external_id.to_s
        after_commit { enqueue(DeleteJob.new(id)) }
      end
    end

    # Sends an event. The customer can be missing.
    def track(type, customer = nil, **properties)
      safely do
        event = {
          "id" => SecureRandom.uuid,
          "type" => type.to_s,
          "external_id" => customer && config.snapshot_class.new(customer).external_id.to_s,
          "occurred_at" => timestamp(Time.current),
          "properties" => properties.as_json
        }.compact
        after_commit { enqueue(EventJob.new(event)) }
      end
    end

    # Opens the alert `key`, or counts one more occurrence. The fields are title, severity
    # (info, warning or critical), category, body, url and data. They are not checked
    # here, because this call often stands in a rescue: the hub names a wrong one.
    def alert(key, **fields)
      safely do
        alert = fields.as_json.merge("key" => key.to_s, "occurred_at" => timestamp(Time.current))
        after_commit do
          remember_alert_call(key, "alert")
          once(AlertJob.sent_key(key), AlertJob::REPEAT) { enqueue(AlertJob.new("alert", alert)) }
        end
      end
    end

    # Resolves the alert `key`. The next alert with this key opens a new one.
    def resolve(key)
      safely do
        after_commit do
          remember_alert_call(key, "resolve")
          Rails.cache.delete(AlertJob.sent_key(key))
          enqueue(AlertJob.new("resolve", { "key" => key.to_s }))
        end
      end
    end

    def timestamp(time)
      time.getutc.iso8601(3)
    end

    private

      # NotImplementedError: a queue adapter that cannot wait raises it, and it is no StandardError.
      def safely(&block)
        Rails.error.handle(StandardError, NotImplementedError, source: SOURCE, &block) if config.active?
        nil
      end

      # A job that starts before the commit would read the old state.
      def after_commit(&block)
        ActiveRecord.after_all_transactions_commit { safely(&block) }
      end

      # Only `false` says that the key is there. A cache that is down gives nil, and the call goes on.
      def once(key, time)
        return if Rails.cache.write(key, true, unless_exist: true, expires_in: time) == false

        begin
          yield
        rescue StandardError, NotImplementedError
          Rails.cache.delete(key)
          raise
        end
      end

      def remember_alert_call(key, action)
        Rails.cache.write(AlertJob.last_call_key(key), action, expires_in: AlertJob::LAST_CALL)
      end

      def enqueue(job, **options)
        job.enqueue(options)
        raise job.enqueue_error if job.enqueue_error
      end
  end
end
