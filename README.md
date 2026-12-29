# matriarch-client

Sends the customers, events and alerts of a Rails app to the Matriarch customer hub at `https://techwright.io`.

- One class of your app describes its customer.
- Each call only enqueues an Active Job. A fault of the hub never reaches a request of your app.
- An outage of up to about a day loses nothing, as long as your queue keeps its jobs.

It needs Ruby 3.2 or later, Rails 8.0 or later, and a queue that can delay a job, such as Solid Queue or Sidekiq.

## Installation

```sh
bundle add matriarch-client
bin/rails generate matriarch:install
```

The generator writes `config/initializers/matriarch.rb` and `app/models/matriarch_customer.rb`.

Add a write token to the credentials with `bin/rails credentials:edit`:

```yaml
matriarch:
  token: mhub_...
```

Then check the token, and look at the snapshot of one customer:

```sh
bin/rails matriarch:check        # calls the hub and prints the product and the scope
bin/rails matriarch:preview 42   # prints the snapshot of the customer with the id 42, sends nothing
```

## Configuration

```ruby
Matriarch.configure do |config|
  config.token = Rails.application.credentials.dig(:matriarch, :token)
  config.customer_class = "User"
  config.customers = -> { User.where(demo: false) }
  config.snapshot = "MatriarchCustomer"
end
```

| Setting | Meaning |
|---|---|
| `token` | A write token. Without it the gem does nothing, and writes one line to the log when the app starts. |
| `customer_class` | The name of the model of a customer. |
| `customers` | A block that returns the relation of the customers to send. `sync` skips a customer outside it. The default is all of `customer_class`. |
| `snapshot` | The name of the class that describes a customer. |
| `on_email_state` | A block that gets a customer whose email address has a state other than `ok` in the hub. See [Email state](#email-state). The default is none. |
| `on_tw_id` | A block that gets a customer and the TechWright id of the person. See [TechWright id](#techwright-id). The default is none. |
| `enabled` | Whether calls go out. The default is true in production and false in each other environment. |
| `url` | The address of the API. The default is `https://techwright.io/api/hub/v1`. Set it to use a local server. |

## Describe a customer

Write one method for each field that your app knows. `customer` is the record. `external_id`, `email` and `signed_up_at` are necessary.

```ruby
class MatriarchCustomer < Matriarch::Snapshot
  def external_id = customer.id
  def email = customer.email
  def email_verified = customer.confirmed_at.present?
  def signed_up_at = customer.created_at

  def subscription
    { plan: "pro", label: "Pro", status: "active", price_cents: 4900, currency: "USD", interval: "month" }
  end

  detail :sites, "Sites", :list
  def sites = customer.sites.pluck(:domain)
end
```

The class that the generator writes shows each field with an example.

`detail key, label, type` adds a fact of your app. The method with the name of the key gives the value:

| Type | Value |
|---|---|
| `:text`, `:link` | a string |
| `:number` | a number |
| `:money` | `{ cents: 4900, currency: "USD" }` |
| `:date` | a date or a time |
| `:boolean` | `true` or `false` |
| `:list` | an array |

The gem checks the shape before it sends. A wrong snapshot is not sent, and the error names each wrong field, but not its value.

Never send a token, a password, or data that belongs to the customers of your customer.

## Calls

Each call returns `nil` and raises nothing. In a transaction, the job is enqueued after the commit.

```ruby
Matriarch.sync(user)
```

Sends the snapshot of a customer about 10 seconds later. More calls in that time send no second one. The job builds the snapshot when it runs, so it sends the present state. A good place is `after_save { Matriarch.sync(self) }`.

```ruby
Matriarch.delete(external_id)
```

Deletes the customer from the hub. `external_id` is the value from your snapshot class.

```ruby
Matriarch.track("subscription.started", user, plan: "pro")
```

Sends an event with its properties. The customer can be left out. The event gets its id and time at the call, so a retry makes no second event.

```ruby
Matriarch.alert("provider_funds:dataforseo",
  title: "DataForSEO has low funds", severity: :critical, category: "provider_funds")
Matriarch.resolve("provider_funds:dataforseo")
```

`alert` opens an alert, or counts one more occurrence on the open one. The key names the problem. `severity` is `:info`, `:warning` or `:critical`. `body`, `url` and `data` (a hash) are possible too. The same key sends one call in 10 minutes. `resolve` closes the alert, and the next `alert` with that key opens a new one.

If a resolution is called before its alert reached the hub, only the resolution is sent.

`sync` and `alert` count through `Rails.cache`, so use a cache that all processes share.

## Full sync

`Matriarch::FullSyncJob` sends all customers in batches of 100. The hub then marks the accounts that were not in it as missing. Put it in the schedule of your app, for example in `config/recurring.yml` of Solid Queue:

```yaml
production:
  matriarch_full_sync:
    class: Matriarch::FullSyncJob
    schedule: every day at 3am
```

Each batch is a job of its own that holds the place of the sync, so after a restart or an outage the sync goes on from the batch that was not sent. If your queue marks a job of a killed process as failed, retry that job to go on.

## Email state

A person can stop the emails, or an address can fail, outside your app. The hub answers each sync with the state of the address. Set `on_email_state` to hear of it:

```ruby
config.on_email_state = ->(customer, state) do
  next if state[:state] == "suspect"
  next if customer.email_stop_at == state[:at]

  customer.update!(marketing_emails: false, email_stop_at: state[:at])
end
```

The job calls the block after `Matriarch.sync` and after each batch of the full sync, one time for each customer whose state is not `ok`. With a full sync each day, a stop arrives after one day at the latest. `customer` is the record, and `state` is a hash:

| Key | Value |
|---|---|
| `:state` | `"suspect"`, `"undeliverable"`, `"complained"` or `"stopped"` |
| `:reason` | a string or `nil` |
| `:source` | a string or `nil` |
| `:at` | the `Time` of the state, or `nil` |

- The same state comes again with each sync, so store `at` and do nothing when it is the same. Then a customer who turns the emails on again in your app stays on. If the block saves the record each time, and a save calls `Matriarch.sync`, the syncs never end.
- A fault in the block goes to `Rails.error` and is not tried again. The sync and the other customers go on, and the next sync calls the block again. The report holds the error as your block raised it.
- With no block, or with a hub that does not send the state, nothing happens.

## TechWright id

The hub gives each person one id, the `tw_id`: `tw_` and 16 small letters and digits. A person who uses two products with the same verified email has the same `tw_id` in both. The hub answers each sync with it. To store it, add a column to the table of your customers that can be empty and is not unique, and set `on_tw_id`:

```ruby
config.on_tw_id = ->(customer, tw_id) do
  customer.update_columns(tw_id: tw_id) if customer.tw_id != tw_id
end
```

The job calls the block after `Matriarch.sync` and after each batch of the full sync, one time for each customer whose answer has a `tw_id`. So the full sync also fills the customers that you had before. `customer` is the record, and `tw_id` is a string.

- The same `tw_id` comes again with each sync, so write it only when it changed. `update_columns` runs no callbacks. If the block runs them, and a save calls `Matriarch.sync`, each new `tw_id` starts one more sync.
- The `tw_id` of a customer can change, for example when the hub finds that two accounts are one person. The next sync brings the new one.
- It is not a key. Find your customers by your own id, and do not use the `tw_id` for a sign-in, an access check, a public address or analytics.
- A fault in the block goes to `Rails.error` and is not tried again. The sync, the other customers and `on_email_state` go on, and the next sync calls the block again. The report holds the error as your block raised it.
- With no block, or with a hub that does not send the `tw_id`, nothing happens.

## When the hub does not answer or refuses

| Fault | What happens |
|---|---|
| Timeout, no connection, 429, 5xx | The job tries again with growing waits, 12 times in about a day, and waits at least as long as `Retry-After` says. After the last attempt the fault goes to `Rails.error`. |
| 401, 403, 422 and each other refusal | No retry. The fault goes to `Rails.error`. |
| A wrong snapshot | No retry. The fault goes to `Rails.error` with the names of the fields. |

These reports hold the status, the code and the names of the fields. They hold no token, no value of a customer and no text of the hub. The jobs do not write their arguments to the log.

## Development

```sh
bundle install
bin/ci
```

`bin/ci` runs RuboCop, bundler-audit, a check of the changelog and the tests. `bundle exec ruby test/fake_hub.rb 4010 mhub_test` starts a small local hub at `http://127.0.0.1:4010/api/hub/v1`.

To release, change `lib/matriarch/version.rb` and add the section of the version to `CHANGELOG.md`. After the merge to `main`, and when CI passes, the Publish workflow pushes the gem to RubyGems, makes the tag and creates the GitHub release.

## Licence

[MIT](LICENSE)
