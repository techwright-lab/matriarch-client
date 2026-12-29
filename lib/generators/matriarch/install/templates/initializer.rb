# Sends the customers, events and alerts of this app to the customer hub.
# Check the token with `bin/rails matriarch:check`.
Matriarch.configure do |config|
  # A write token of this product. Without a token the gem does nothing.
  # Add it with `bin/rails credentials:edit`:
  #
  #   matriarch:
  #     token: mhub_...
  config.token = Rails.application.credentials.dig(:matriarch, :token)

  # The model of a customer.
  config.customer_class = "User"

  # The customers that the hub gets. A customer outside this relation is not sent.
  # The default is all of them.
  # config.customers = -> { User.where(demo: false) }

  # The class that describes a customer: app/models/matriarch_customer.rb.
  config.snapshot = "MatriarchCustomer"

  # Stores the TechWright id of the person, which the hub answers to each sync. It needs a
  # column `tw_id` that can be empty and is not unique. The write must start no new sync.
  # config.on_tw_id = ->(customer, tw_id) do
  #   customer.update_columns(tw_id: tw_id) if customer.tw_id != tw_id
  # end

  # Calls go out in production only. Set this to change that.
  # config.enabled = Rails.env.production?
end
