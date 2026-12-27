# frozen_string_literal: true

module Matriarch
  class Railtie < Rails::Railtie
    config.after_initialize do
      Rails.logger.warn("matriarch-client: there is no token, so nothing goes to the hub.") unless Matriarch.config.token
    end
  end
end
