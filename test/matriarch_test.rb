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

  private

    def run_job_or_start
      jobs.empty? ? Matriarch::FullSyncJob.perform_now : run_job
    end
end
