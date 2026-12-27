# frozen_string_literal: true

require "rails/generators"

module Matriarch
  module Generators
    class InstallGenerator < Rails::Generators::Base
      source_root File.expand_path("templates", __dir__)
      desc "Writes the initializer and the class that describes a customer."

      def copy_initializer
        copy_file "initializer.rb", "config/initializers/matriarch.rb"
      end

      def copy_snapshot
        copy_file "matriarch_customer.rb", "app/models/matriarch_customer.rb"
      end
    end
  end
end
