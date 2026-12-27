# frozen_string_literal: true

module Rails
  module Command
    class MatriarchCommand < Base
      desc "check", "Call the hub with the token of this app"
      def check
        boot_application!
        config = Matriarch.config
        fail_with "There is no token. Set config.token in config/initializers/matriarch.rb." unless config.token

        answer = config.connection.ping
        say "The hub at #{config.url} accepts the token."
        say "Product: #{answer.dig("product", "name")}"
        say "Scope: #{answer["scope"]}"
        say "Calls from this environment (#{Rails.env}) are off: config.enabled is false." unless config.enabled
      rescue Matriarch::Error => error
        fail_with error.message
      end

      desc "preview ID", "Print the snapshot of one customer and send nothing"
      def preview(id)
        boot_application!
        config = Matriarch.config
        at = Time.current
        customer = config.customer_model.find_by(config.customer_model.primary_key => id)
        fail_with "There is no #{config.customer_class} with the id #{id}." unless customer

        say JSON.pretty_generate(config.snapshot_class.new(customer).to_h(at: at))
      rescue Matriarch::Error => error
        fail_with error.message
      end

      private

        def fail_with(message)
          error message
          exit 1
        end
    end
  end
end
