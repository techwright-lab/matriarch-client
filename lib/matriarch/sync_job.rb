# frozen_string_literal: true

module Matriarch
  # Sends the present state of one customer.
  class SyncJob < Job
    # Changes in this time go out as one snapshot.
    WAIT = 10.seconds
    # How long a waiting job stands for later changes, if it never runs.
    PENDING = 10.minutes

    def self.pending_key(id) = "matriarch/sync/#{id}"

    def perform(id)
      # First, so a change from here on gets a job of its own.
      Rails.cache.delete(self.class.pending_key(id))
      at = Time.current
      relation = Matriarch.config.customers
      customer = relation.find_by(relation.klass.primary_key => id) or return

      answer = hub.put_customer(Matriarch.config.snapshot_class.new(customer).to_h(at: at))
      give_email_states([ [ customer, answer ] ])
    end
  end
end
