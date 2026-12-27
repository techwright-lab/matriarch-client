# frozen_string_literal: true

module Matriarch
  # Opens or resolves an alert. After an outage the attempts come back in any order,
  # so a call that a later opposite call for the same key replaced is not sent.
  class AlertJob < Job
    # The same key within this time sends one call.
    REPEAT = 10.minutes
    LAST_CALL = 2.days

    def self.sent_key(key) = "matriarch/alert/#{key}"
    def self.last_call_key(key) = "matriarch/alert-last-call/#{key}"

    def perform(action, alert)
      key = alert.fetch("key")
      last = Rails.cache.read(self.class.last_call_key(key))
      return if last && last != action

      action == "resolve" ? hub.resolve_alert(key) : hub.post_alert(alert)
    end
  end
end
