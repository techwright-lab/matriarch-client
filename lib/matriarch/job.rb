# frozen_string_literal: true

module Matriarch
  # The base of the gem's jobs: what happens when the hub is down or refuses.
  class Job < ActiveJob::Base
    # The waits double from 40 seconds, so the last of 12 attempts comes after about a day.
    ATTEMPTS = 12
    FIRST_WAIT = 40

    # Arguments can hold personal data.
    self.log_arguments = false

    before_perform { throw :abort unless Matriarch.config.active? }

    rescue_from(Refused, InvalidSnapshot) { |error| report(error) }

    rescue_from(Unavailable) do |error|
      executions < ATTEMPTS ? retry_job(wait: wait_after(error)) : report(error)
    end

    private

      def hub
        Matriarch.config.connection
      end

      # The jitter keeps the jobs of one outage from coming back at the same moment.
      def wait_after(error)
        growing = FIRST_WAIT * 2**(executions - 1) * rand(1.0..1.15)
        [ growing, error.retry_after.to_f ].max.seconds
      end

      # `job` replaces the job that Rails puts in the context, because that one holds the arguments.
      def report(error)
        context = { job: self.class.name }
        context[:status] = error.status if error.respond_to?(:status)
        context[:code] = error.code if error.respond_to?(:code)
        context[:fields] = error.fields if error.respond_to?(:fields)
        Rails.error.report(error, handled: true, context: context, source: SOURCE)
      end
  end
end
