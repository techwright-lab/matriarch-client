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

      # Gives the blocks of the product what the hub answered, from pairs of a customer and the
      # answer. A hub that does not know a field leaves it out.
      def give_answers(answers)
        give(Matriarch.config.on_email_state, answers) { |answer| email_state(answer) }
        give(Matriarch.config.on_tw_id, answers) { |answer| answer["tw_id"] }
      end

      # Calls `block` with each customer and the value that the given block finds in its answer.
      def give(block, answers)
        return unless block

        errors = []
        answers.each do |customer, answer|
          value = yield(answer) if answer.is_a?(Hash)
          block.call(customer, value) unless value.nil?
        rescue StandardError => error
          errors << error
        end
        report_once(errors)
      end

      # The email state of an answer, or nil when it is ok.
      def email_state(answer)
        state = answer["email_state"]
        return if state.nil? || state["state"] == "ok"

        at = state["at"] && Time.iso8601(state["at"])
        { state: state["state"], reason: state["reason"], source: state["source"], at: at }
      end

      # The same fault of many customers is reported one time.
      def report_once(errors)
        errors.uniq { |error| [ error.class, error.message ] }.each { |error| report(error) }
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
