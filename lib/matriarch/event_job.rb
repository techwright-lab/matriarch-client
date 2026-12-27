# frozen_string_literal: true

module Matriarch
  # Sends one event. Its id is in the arguments, so each attempt sends the same id.
  class EventJob < Job
    def perform(event)
      answer = hub.post_events([ event ])
      report(Refused.new("The hub refused the event", status: 202)) if answer["refused"].to_i.positive?
    end
  end
end
