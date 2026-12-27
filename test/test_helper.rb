# frozen_string_literal: true

ENV["RAILS_ENV"] = "test"

require "active_job/railtie"
require "matriarch/client"
require "active_support/test_case"
require "active_support/testing/time_helpers"
require "minitest/autorun"
require_relative "fake_hub"

class TestApp < Rails::Application
  config.root = __dir__
  config.eager_load = false
  config.secret_key_base = "test"
  config.logger = Logger.new(nil)
  config.cache_store = :memory_store
  config.active_job.queue_adapter = :test
end
TestApp.initialize!

ActiveRecord::Base.establish_connection(adapter: "sqlite3", database: ":memory:")
ActiveRecord::Schema.verbose = false
ActiveRecord::Schema.define do
  create_table(:users) do |t|
    t.string :email
    t.string :plan
    t.timestamps
  end
end

class User < ActiveRecord::Base; end

class UserSnapshot < Matriarch::Snapshot
  def external_id = customer.id
  def email = customer.email
  def signed_up_at = customer.created_at
  def subscription = { plan: customer.plan }
end

class ErrorLog
  attr_reader :reports

  def initialize = @reports = []
  def report(error, context:, **) = reports << [ error, context ]
end

class HubTest < ActiveSupport::TestCase
  TOKEN = "mhub_#{"x" * 40}"

  setup do
    @hub = FakeHub.new(token: TOKEN)
    @hub_thread = Thread.new { @hub.run }
    @hub.wait_until_started
    @errors = ErrorLog.new
    Rails.error.subscribe(@errors)
    Rails.cache.clear
    jobs.clear
    User.delete_all
    Matriarch.instance_variable_set(:@config, nil)
    Matriarch.configure do |config|
      config.token = TOKEN
      config.enabled = true
      config.url = @hub.url
      config.customer_class = "User"
      config.snapshot = "UserSnapshot"
    end
  end

  teardown do
    @hub.stop
    @hub_thread.join
    Rails.error.unsubscribe(@errors)
  end

  private

    def jobs = ActiveJob::Base.queue_adapter.enqueued_jobs

    # Runs the oldest waiting job, as a worker does after its wait.
    def run_job = ActiveJob::Base.execute(jobs.shift)

    # The seconds until the last job that was enqueued runs.
    def wait = jobs.last["scheduled_at"].then { |at| Time.iso8601(at.to_s) - Time.current }

    def create_user(**attributes) = User.create!(email: "person@example.com", **attributes)
end
