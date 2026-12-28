# frozen_string_literal: true

module Matriarch
  # Sends all customers. Each run does one step and enqueues the next one with the id
  # of the sync and the last customer, so after a restart or an outage the sync goes on
  # from the batch that was not sent.
  class FullSyncJob < Job
    BATCH = 100
    PAUSE = 2.seconds

    def perform(sync_id = nil, last_id = nil)
      return go_on(hub.start_sync.fetch("id")) unless sync_id

      at = Time.current
      customers = batch_after(last_id)
      return hub.finish_sync(sync_id) if customers.empty?

      deliver(with_snapshots(customers, at, sync_id))
      go_on(sync_id, customers.last.id)
    end

    private

      def go_on(sync_id, last_id = nil)
        self.class.set(wait: PAUSE).perform_later(sync_id, last_id) || raise(Error, "The next batch did not go to the queue")
      end

      def batch_after(last_id)
        relation = Matriarch.config.customers
        key = relation.klass.primary_key
        relation = relation.where(relation.klass.arel_table[key].gt(last_id)) if last_id
        relation.reorder(key => :asc).limit(BATCH).to_a
      end

      # Pairs of a customer and its snapshot. One wrong customer must not stop the others.
      def with_snapshots(customers, at, sync_id)
        errors = []
        batch = customers.filter_map do |customer|
          [ customer, Matriarch.config.snapshot_class.new(customer).to_h(at: at, sync_id: sync_id) ]
        rescue StandardError => error
          errors << error
          nil
        end
        report_once(errors)
        batch
      end

      def deliver(batch)
        return if batch.empty?

        results = Array(hub.put_customers(batch.map(&:last))["results"])
        refused = results.count { |result| result.is_a?(Hash) && result["error"] }
        report(Refused.new("The hub refused #{refused} customers of a batch", status: 200)) if refused.positive?
        # The hub answers in the order of the batch.
        give_email_states(batch.map(&:first).zip(results))
      rescue Refused => error
        # 413: the batch is over 1 MB.
        raise unless error.status == 413
        return report(error) if batch.one?

        batch.each_slice((batch.size / 2.0).ceil) { |half| deliver(half) }
      end
  end
end
