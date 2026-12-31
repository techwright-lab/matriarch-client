# frozen_string_literal: true

require "json"
require "webrick"

# A small local hub that follows the contract. Tests read `calls` and put answers in `answers`.
# `email_states` and `tw_ids` hold the email state and the tw_id of a customer by its external_id.
# With no entry the answer has no such field, as from a hub that does not know it.
# Run it alone with `bundle exec ruby test/fake_hub.rb PORT TOKEN`.
class FakeHub
  RESULTS = %w[sent delivered bounced complained unsubscribed opened clicked].freeze
  Call = Struct.new(:verb, :path, :body, :headers)

  # WEBrick's own handler for a block refuses DELETE.
  class Servlet < WEBrick::HTTPServlet::AbstractServlet
    def service(request, response) = @options.first.call(request, response)
  end

  attr_reader :calls, :answers, :email_states, :tw_ids

  def initialize(token:, port: 0, log: nil)
    @token = token
    @log = log
    @calls = []
    @answers = []
    @email_states = {}
    @tw_ids = {}
    @seen_events = {}
    @started = Queue.new
    @server = WEBrick::HTTPServer.new(BindAddress: "127.0.0.1", Port: port, AccessLog: [], DoNotReverseLookup: true,
      Logger: WEBrick::Log.new(File::NULL), StartCallback: -> { @started << true })
    @server.mount("/", Servlet, method(:handle))
  end

  def url = "http://127.0.0.1:#{@server.config[:Port]}/api/hub/v1"
  def run = @server.start
  def stop = @server.shutdown

  # A server that stops before it has started never ends.
  def wait_until_started = @started.pop

  # Answers the next call with this status, in place of the answer of the contract.
  def answer_next(status, body = {}, headers = {})
    answers << [ status, body, headers ]
  end

  private

    def handle(request, response)
      raw = request.body
      body = JSON.parse(raw) if raw && !raw.empty?
      call = Call.new(request.request_method, request.unparsed_uri.delete_prefix("/api/hub/v1"), body, request.header)
      calls << call
      status, answer, headers = answers.shift || answer_for(call)
      @log&.puts("#{call.verb} #{call.path} -> #{status} #{JSON.generate(body) if body}")
      response.status = status
      headers&.each { |name, value| response[name] = value }
      return if status == 204

      response["Content-Type"] = "application/json"
      response.body = JSON.generate(answer)
    end

    def answer_for(call)
      return [ 401, { error: { code: "unauthorized", message: "No valid token", fields: {} } } ] unless
        call.headers["authorization"] == [ "Bearer #{@token}" ]

      case [ call.verb, call.path ]
      in [ "GET", "/ping" ] then [ 200, { product: { key: "example", name: "Example" }, scope: "write" } ]
      in [ "POST", "/customers/batch" ]
        [ 200, { results: call.body["customers"].map { |item| result_for(item) } } ]
      in [ "PUT", %r{\A/customers/[^/]+\z} ] then [ 200, result_for(call.body) ]
      in [ "DELETE", %r{\A/customers/[^/]+\z} ] then [ 204 ]
      in [ "POST", "/events" ] then [ 202, count_events(call.body["events"]) ]
      in [ "POST", "/alerts" | "/alerts/resolve" ] then [ 202, {} ]
      in [ "PUT", %r{\A/campaigns/[^/]+\z} ] then [ 200, { key: campaign_key(call), result: "created" } ]
      in [ "POST", %r{\A/campaigns/[^/]+/totals\z} ] then [ 202, { key: campaign_key(call), accepted: call.body.keys } ]
      in [ "POST", "/results" ] then [ 202, count_results(call.body["results"]) ]
      in [ "POST", "/syncs" ] then [ 201, { id: "sync_1" } ]
      in [ "POST", %r{\A/syncs/[^/]+/finish\z} ] then [ 200, { missing: 0 } ]
      else [ 404, { error: { code: "not_found", message: "Not found", fields: {} } } ]
      end
    end

    def result_for(customer)
      id = customer["external_id"]
      { external_id: id, result: "ok", email_state: @email_states[id], tw_id: @tw_ids[id] }.compact
    end

    def campaign_key(call) = URI.decode_uri_component(call.path.split("/")[2])

    def count_results(results)
      known, refused = results.partition { |result| RESULTS.include?(result["result"]) }
      { accepted: known.size, duplicate: 0, refused: refused.size }
    end

    def count_events(events)
      duplicate, accepted = events.partition { |event| @seen_events[event["id"]] }
      accepted.each { |event| @seen_events[event["id"]] = true }
      { accepted: accepted.size, duplicate: duplicate.size, refused: 0 }
    end
end

if $PROGRAM_NAME == __FILE__
  $stdout.sync = true
  hub = FakeHub.new(port: Integer(ARGV.fetch(0)), token: ARGV.fetch(1), log: $stdout)
  trap("TERM") { hub.stop }
  hub.run
end
