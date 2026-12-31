# frozen_string_literal: true

module Matriarch
  # Sends the totals of a campaign, for a sender that does not know the people.
  class EmailTotalsJob < Job
    def perform(key, counts)
      hub.post_totals(key, counts)
    end
  end
end
