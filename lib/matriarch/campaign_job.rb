# frozen_string_literal: true

require "digest"
require "json"

module Matriarch
  # Makes a campaign in the hub, or changes its facts.
  class CampaignJob < Job
    # The same campaign with the same facts within this time sends one call.
    REPEAT = 1.day

    def self.sent_key(key, facts) = "matriarch/campaign/#{Digest::SHA256.hexdigest(JSON.generate([ key, facts ]))}"

    def perform(key, facts)
      hub.put_campaign(key, facts)
    end
  end
end
