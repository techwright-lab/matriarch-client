# frozen_string_literal: true

require "test_helper"

class MatriarchTest < HubTest
  test "with no token a call does nothing" do
    Matriarch.config.token = nil

    Matriarch.sync(create_user)
    Matriarch.track("account.created")
    Matriarch.alert("disk", title: "Full", severity: :critical)
    Matriarch::FullSyncJob.perform_now

    assert_empty jobs
    assert_empty @hub.calls
    assert_empty @errors.reports
  end

  test "an outage is retried with growing waits for about a day" do
    freeze_time
    Matriarch.delete("1")
    waits = []
    loop do
      @hub.answer_next(503)
      run_job
      break if jobs.empty?
      waits << wait
    end

    assert_equal waits.sort, waits
    assert_in_delta 24.hours, waits.sum, 3.hours
    assert_equal [ Matriarch::Unavailable ], @errors.reports.map { |error, _| error.class }
  end

  test "a retry waits for the time of Retry-After" do
    freeze_time
    @hub.answer_next(429, {}, "Retry-After" => "300")
    Matriarch.delete("1")
    run_job

    assert_equal 300, wait
    run_job
    assert_equal %w[DELETE DELETE], @hub.calls.map(&:verb)
    assert_empty jobs
  end

  test "a hub that does not listen is retried" do
    Matriarch.config.url = "http://127.0.0.1:1"
    Matriarch.delete("1")
    run_job

    assert_equal 1, jobs.size
    assert_empty @errors.reports
  end

  test "a refusal is reported with no personal data and not retried" do
    [ 401, 403, 422 ].each do |status|
      @hub.answer_next(status, { error: { code: "invalid", message: "person@example.com is wrong", fields: { email: "person@example.com" } } })
      Matriarch.sync(create_user)
      run_job

      error, context = @errors.reports.last
      assert_equal status, error.status
      assert_equal %w[email], error.fields
      assert_no_match(/person@example|#{TOKEN}/, [ error.message, error.inspect, context ].inspect)
      assert_equal "Matriarch::SyncJob", context[:job]
    end
    assert_empty jobs
    assert_equal 3, @errors.reports.size
  end

  test "a wrong field is named and nothing is sent" do
    user = create_user
    def user.plan = 12
    snapshot = Class.new(UserSnapshot) do
      def signed_up_at = "yesterday"
      def status = "gone"
      detail :sites, "Sites", :list
      def sites = "example.com"
    end

    error = assert_raises(Matriarch::InvalidSnapshot) { snapshot.new(user).to_h(at: Time.current) }
    assert_equal %w[signed_up_at status subscription.plan details.sites].sort, error.fields.sort

    User.update_all(email: nil)
    Matriarch.sync(user)
    run_job
    assert_equal [ [ "email" ] ], @errors.reports.map { |reported, _| reported.fields }
    assert_empty @hub.calls
  end

  test "an event keeps its id and time over retries" do
    @hub.answer_next(500)
    Matriarch.track("subscription.started", create_user, plan: "pro")
    run_job
    travel 1.minute
    run_job

    first, second = @hub.calls.map { |call| call.body["events"].sole }
    assert_equal first, second
    assert_equal({ "plan" => "pro" }, first["properties"])
  end

  test "many changes in a short time send one snapshot with the present state" do
    user = create_user
    10.times do |number|
      user.update!(plan: "plan-#{number}")
      Matriarch.sync(user)
    end
    assert_equal 1, jobs.size
    run_job
    assert_equal [ "plan-9" ], @hub.calls.map { |call| call.body.dig("subscription", "plan") }

    Matriarch.sync(user)
    assert_equal 1, jobs.size
  end

  test "a full sync goes on from the batch that was not sent" do
    User.insert_all!(Array.new(250) { |number| { email: "#{number}@example.com" } })
    2.times { run_job_or_start }
    @hub.answer_next(503)
    run_job
    run_job until jobs.empty?

    batches = @hub.calls.select { |call| call.path == "/customers/batch" }.map { |call| call.body["customers"] }
    assert_equal [ 100, 100, 100, 50 ], batches.map(&:size)
    assert_equal batches[1].pluck("external_id"), batches[2].pluck("external_id")
    assert_equal User.count, batches.flatten.pluck("external_id").uniq.size
    assert_equal [ "sync_1" ], batches.flatten.pluck("sync_id").uniq
    assert_equal [ "/syncs", "/syncs/sync_1/finish" ], @hub.calls.map(&:path).grep(/syncs/)
  end

  test "a sync gives the product an email state that is not ok" do
    given = []
    Matriarch.config.on_email_state = ->(customer, state) { given << [ customer, state ] }
    stopped, fine, unknown = Array.new(3) { create_user }
    @hub.email_states[stopped.id.to_s] = stop
    @hub.email_states[fine.id.to_s] = { state: "ok", reason: nil, source: nil, at: nil }

    [ stopped, fine, unknown ].each { |user| Matriarch.sync(user) }
    run_job until jobs.empty?

    assert_equal 3, @hub.calls.size
    at = Time.utc(2026, 12, 28, 9, 30)
    assert_equal [ [ stopped, { state: "stopped", reason: "unsubscribed", source: "resend", at: at } ] ], given
    assert_empty @errors.reports
  end

  test "with no block an email state changes nothing" do
    user = create_user
    @hub.email_states[user.id.to_s] = stop

    Matriarch.sync(user)
    run_job
    Matriarch::FullSyncJob.perform_now
    run_job until jobs.empty?

    assert_equal [ "/customers/#{user.id}", "/syncs", "/customers/batch", "/syncs/sync_1/finish" ], @hub.calls.map(&:path)
    assert_empty @errors.reports
  end

  test "a full sync gives each email state to its own customer, also when the hub wants smaller batches" do
    given = []
    Matriarch.config.on_email_state = ->(customer, state) { given << [ customer.id, state[:reason] ] }
    users = Array.new(6) { create_user }
    users.first.update!(email: nil)
    expected = users.values_at(1, 3, 5).map { |user| [ user.id, "reason #{user.id}" ] }
    expected.each { |id, reason| @hub.email_states[id.to_s] = stop.merge(reason: reason) }

    Matriarch::FullSyncJob.perform_now
    @hub.answer_next(413)
    run_job until jobs.empty?

    assert_equal [ 5, 3, 2 ], @hub.calls.filter_map { |call| call.body["customers"]&.size }
    assert_equal expected, given
  end

  test "a fault in the block for an email state is reported and stops nothing" do
    given = []
    Matriarch.config.on_email_state = lambda do |customer, _state|
      given << customer.id
      raise "The block failed"
    end
    users = Array.new(101) { create_user }
    users.each { |user| @hub.email_states[user.id.to_s] = stop }

    Matriarch.sync(users.first)
    run_job
    assert_equal [ "The block failed" ], @errors.reports.map { |error, _| error.message }
    assert_equal({ job: "Matriarch::SyncJob" }, @errors.reports.sole.last.slice(:job))

    Matriarch::FullSyncJob.perform_now
    run_job until jobs.empty?
    assert_equal [ users.first.id, *users.map(&:id) ], given
    assert_equal "/syncs/sync_1/finish", @hub.calls.last.path
    # One report for the sync, and one for each of the two batches.
    assert_equal 3, @errors.reports.size
  end

  test "a sync gives the product the tw_id of each answer that has one" do
    given = []
    Matriarch.config.on_tw_id = ->(customer, tw_id) { given << [ customer, tw_id ] }
    known, unknown = Array.new(2) { create_user }
    @hub.tw_ids[known.id.to_s] = "tw_a1b2c3d4e5f6g7h8"

    [ known, unknown, known ].each do |user|
      Matriarch.sync(user)
      run_job
    end

    assert_equal 3, @hub.calls.size
    assert_equal [ [ known, "tw_a1b2c3d4e5f6g7h8" ] ] * 2, given
    assert_empty @errors.reports
  end

  test "with no block a tw_id changes nothing" do
    user = create_user
    @hub.tw_ids[user.id.to_s] = "tw_a1b2c3d4e5f6g7h8"

    Matriarch.sync(user)
    run_job
    Matriarch::FullSyncJob.perform_now
    run_job until jobs.empty?

    assert_equal [ "/customers/#{user.id}", "/syncs", "/customers/batch", "/syncs/sync_1/finish" ], @hub.calls.map(&:path)
    assert_empty @errors.reports
  end

  test "a full sync gives each tw_id to its own customer, also when the hub wants smaller batches" do
    given = []
    Matriarch.config.on_tw_id = ->(customer, tw_id) { given << [ customer.id, tw_id ] }
    users = Array.new(6) { create_user }
    users.first.update!(email: nil)
    expected = users.values_at(1, 3, 5).map { |user| [ user.id, "tw_#{user.id}" ] }
    expected.each { |id, tw_id| @hub.tw_ids[id.to_s] = tw_id }

    Matriarch::FullSyncJob.perform_now
    @hub.answer_next(413)
    run_job until jobs.empty?

    assert_equal [ 5, 3, 2 ], @hub.calls.filter_map { |call| call.body["customers"]&.size }
    assert_equal expected, given
  end

  test "a fault in the block for a tw_id is reported and stops neither the sync nor the email state" do
    given = []
    stopped = []
    Matriarch.config.on_email_state = ->(customer, _state) { stopped << customer.id }
    Matriarch.config.on_tw_id = lambda do |customer, _tw_id|
      given << customer.id
      raise "The block failed"
    end
    users = Array.new(101) { create_user }
    users.each do |user|
      @hub.email_states[user.id.to_s] = stop
      @hub.tw_ids[user.id.to_s] = "tw_#{user.id}"
    end

    Matriarch.sync(users.first)
    run_job
    assert_equal [ "The block failed" ], @errors.reports.map { |error, _| error.message }
    assert_equal({ job: "Matriarch::SyncJob" }, @errors.reports.sole.last.slice(:job))

    Matriarch::FullSyncJob.perform_now
    run_job until jobs.empty?
    assert_equal [ users.first.id, *users.map(&:id) ], given
    assert_equal given, stopped
    assert_equal "/syncs/sync_1/finish", @hub.calls.last.path
    # One report for the sync, and one for each of the two batches.
    assert_equal 3, @errors.reports.size
  end

  test "a fault in the block for an email state does not stop the tw_id" do
    given = []
    Matriarch.config.on_email_state = ->(_customer, _state) { raise "The block failed" }
    Matriarch.config.on_tw_id = ->(_customer, tw_id) { given << tw_id }
    user = create_user
    @hub.email_states[user.id.to_s] = stop
    @hub.tw_ids[user.id.to_s] = "tw_a1b2c3d4e5f6g7h8"

    Matriarch.sync(user)
    run_job

    assert_equal [ "tw_a1b2c3d4e5f6g7h8" ], given
    assert_equal 1, @errors.reports.size
  end

  private

    def stop = { state: "stopped", reason: "unsubscribed", source: "resend", at: "2026-12-28T09:30:00.000Z" }

    def run_job_or_start
      jobs.empty? ? Matriarch::FullSyncJob.perform_now : run_job
    end
end
