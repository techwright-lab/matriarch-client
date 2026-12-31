# frozen_string_literal: true

module Matriarch
  # Sends one result of one email. The hub counts the same result of an email one time.
  class EmailResultJob < Job
    def perform(result)
      answer = hub.post_results([ result ])
      report(Refused.new("The hub refused the email result", status: 202)) if answer["refused"].to_i.positive?
    end
  end
end
