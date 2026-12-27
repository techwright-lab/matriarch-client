# Describes a customer for the customer hub. Write one method for each field that this
# app knows, and leave out the rest. `customer` is the record.
#
# See the result with `bin/rails matriarch:preview ID`. It sends nothing.
#
# Never send a token, a password, or data that belongs to the customer's own customers.
class MatriarchCustomer < Matriarch::Snapshot
  # Necessary. The external_id must stay the same for the life of the customer.
  def external_id = customer.id
  def email = customer.email
  def signed_up_at = customer.created_at

  # The hub joins the accounts of two products only when the email is verified.
  # def email_verified = customer.confirmed_at.present?

  # def name = customer.name
  # def avatar_url = nil
  # def locale = "en"
  # def time_zone = "Europe/Berlin"
  # def location = "Berlin"
  # def admin_url = "https://example.com/admin/users/#{customer.id}"

  # active or disabled
  # def status = "active"

  # def activated_at = customer.activated_at
  # def last_active_at = customer.last_seen_at

  # def acquisition
  #   { source: "newsletter", medium: "email", campaign: nil, referrer: nil, landing_page: "/" }
  # end

  # def onboarding
  #   { stage: "add_site", label: "Add a site", complete: false }
  # end

  # status: free, trialing, active, past_due, canceled or expired. interval: month or year.
  # def subscription
  #   {
  #     plan: "pro", label: "Pro", status: "active", price_cents: 4900, currency: "USD", interval: "month",
  #     started_at: customer.subscribed_at, current_period_end: nil, cancel_at_period_end: false,
  #     canceled_at: nil, provider: "stripe"
  #   }
  # end

  # basis: signup_checkbox or existing_user_assumed
  # def consent
  #   { basis: "signup_checkbox", version: "2026-01", accepted_at: customer.terms_accepted_at }
  # end

  # state: ok, undeliverable, complained or stopped
  # def email_state
  #   { state: "ok", reason: nil, at: nil }
  # end

  # Facts of this app, in the order in which the hub shows them. The method with the name
  # of the key gives the value. Types: text, number, money, date, boolean, link and list.
  # Money is { cents: 4900, currency: "USD" }.
  # detail :sites, "Sites", :list
  # def sites = customer.sites.pluck(:domain)
end
