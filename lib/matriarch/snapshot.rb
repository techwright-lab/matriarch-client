# frozen_string_literal: true

module Matriarch
  # The base class of the class in which a product describes its customer.
  #
  #   class MatriarchCustomer < Matriarch::Snapshot
  #     def external_id = customer.id
  #     def email = customer.email
  #     def signed_up_at = customer.created_at
  #
  #     detail :sites, "Sites", :list
  #     def sites = customer.sites.pluck(:domain)
  #   end
  #
  # Each field of FIELDS is a method that returns nil until the product writes it.
  class Snapshot
    FIELDS = {
      external_id: :id,
      email: :text,
      email_verified: :boolean,
      name: :text,
      avatar_url: :text,
      locale: :text,
      time_zone: :text,
      location: :text,
      status: %w[active disabled],
      signed_up_at: :time,
      activated_at: :time,
      last_active_at: :time,
      acquisition: { source: :text, medium: :text, campaign: :text, referrer: :text, landing_page: :text },
      onboarding: { stage: :text, label: :text, complete: :boolean },
      subscription: {
        plan: :text, label: :text, status: %w[free trialing active past_due canceled expired],
        price_cents: :integer, currency: :text, interval: %w[month year],
        started_at: :time, current_period_end: :time, cancel_at_period_end: :boolean, canceled_at: :time,
        provider: :text
      },
      consent: { basis: %w[signup_checkbox existing_user_assumed], version: :text, accepted_at: :time },
      email_state: { state: %w[ok undeliverable complained stopped], reason: :text, at: :time },
      admin_url: :text
    }.freeze
    REQUIRED = %i[external_id email signed_up_at].freeze
    DETAIL_TYPES = %i[text number money date boolean link list].freeze

    FIELDS.each_key { |field| define_method(field) { nil } }

    class << self
      # Adds a fact of the product. The method with the name of the key gives its value.
      def detail(key, label, type)
        unless DETAIL_TYPES.include?(type)
          raise ArgumentError, "detail :#{key} has the type #{type.inspect}; use one of #{DETAIL_TYPES.join(", ")}"
        end

        self.details = details + [ { key: key, label: label, type: type } ]
      end
    end

    class_attribute :details, instance_accessor: false, default: []

    attr_reader :customer

    def initialize(customer)
      @customer = customer
    end

    # The snapshot as the contract wants it. `at` is a time before the customer was
    # read, so of two snapshots the one with the newer data also has the newer time.
    def to_h(at:, sync_id: nil)
      problems = {}
      fields = FIELDS.to_h { |field, type| [ field, convert(field, public_send(field), type, problems) ] }
      REQUIRED.each { |field| problems[field.to_s] ||= "is missing" if fields[field].blank? }
      details = self.class.details.map do |detail|
        value = convert("details.#{detail[:key]}", public_send(detail[:key]), detail[:type], problems)
        detail.merge(value: value)
      end
      raise InvalidSnapshot, problems if problems.any?

      { external_id: fields[:external_id], snapshot_at: Matriarch.timestamp(at), sync_id: sync_id, **fields, details: details }
    end

    private

      def convert(name, value, type, problems)
        return if value.nil?

        case type
        when Hash then return convert_group(name, value, type, problems) if value.is_a?(Hash)
        when Array then return value.to_s if type.include?(value.to_s)
        when :id then return value.to_s if value.is_a?(String) || value.is_a?(Integer)
        when :text, :link then return value.to_s if value.is_a?(String) || value.is_a?(Symbol)
        when :boolean then return value if value == true || value == false
        when :integer then return value if value.is_a?(Integer)
        when :number then return number(value) if value.is_a?(Numeric)
        when :time then return Matriarch.timestamp(value) if value.acts_like?(:time)
        when :date then return date(value) if value.acts_like?(:date) || value.acts_like?(:time)
        when :list then return value.map(&:to_s) if value.is_a?(Array)
        when :money then return money(value) if money?(value)
        end

        problems[name.to_s] = expectation(type)
        nil
      end

      def convert_group(name, values, types, problems)
        values = values.symbolize_keys
        (values.keys - types.keys).each { |key| problems["#{name}.#{key}"] = "is not a field of the contract" }
        types.to_h { |key, type| [ key, convert("#{name}.#{key}", values[key], type, problems) ] }
      end

      def expectation(type)
        case type
        when Hash then "must be a hash"
        when Array then "must be one of #{type.join(", ")}"
        when :id then "must be a string or an integer"
        when :boolean then "must be true or false"
        when :list then "must be an array"
        when :money then "must be a hash with cents (an integer) and currency"
        when :integer then "must be an integer"
        else "must be a #{type}"
        end
      end

      def number(value)
        value.is_a?(Integer) ? value : value.to_f
      end

      def date(value)
        value.to_date.iso8601
      end

      def money?(value)
        value.is_a?(Hash) && (value.symbolize_keys in { cents: Integer, currency: String })
      end

      def money(value)
        value.symbolize_keys.slice(:cents, :currency)
      end
  end
end
