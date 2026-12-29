# frozen_string_literal: true

module Matriarch
  class Configuration
    URL = "https://techwright.io/api/hub/v1"

    # `on_email_state` gets the customer and the state that the hub answered, when it is not ok.
    # `on_tw_id` gets the customer and the TechWright id of the person that the hub answered.
    attr_accessor :customer_class, :snapshot, :url, :on_email_state, :on_tw_id
    attr_writer :customers, :enabled
    attr_reader :token

    def initialize
      @url = URL
    end

    def token=(value)
      @token = value.to_s.strip.presence
    end

    def enabled
      @enabled.nil? ? Rails.env.production? : @enabled
    end

    # True when calls go to the hub.
    def active?
      enabled && token.present?
    end

    # The relation of all customers. Only a customer in it is sent.
    def customers
      @customers ? @customers.call : customer_model.all
    end

    def customer_model
      customer_class.to_s.constantize
    end

    def snapshot_class
      snapshot.to_s.constantize
    end

    def connection
      Connection.new(url: url, token: token)
    end

    def inspect
      "#<#{self.class} url=#{url.inspect} enabled=#{enabled} token=#{token ? "[FILTERED]" : "nil"}>"
    end
  end
end
