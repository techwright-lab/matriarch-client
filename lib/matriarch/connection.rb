# frozen_string_literal: true

require "erb"
require "json"
require "net/http"
require "openssl"
require "time"

module Matriarch
  # The calls of the hub's API, version 1. Each call returns the parsed body, or
  # raises Unavailable (try again later) or Refused (do not try again).
  class Connection
    OPEN_TIMEOUT = 5
    READ_TIMEOUT = 10
    # The hub stores up to 100 customers before it answers.
    BATCH_READ_TIMEOUT = 30
    NETWORK_ERRORS = [
      Timeout::Error, SystemCallError, SocketError, IOError, OpenSSL::SSL::SSLError,
      Net::ProtocolError, Net::HTTPBadResponse, Net::HTTPHeaderSyntaxError
    ].freeze

    def initialize(url:, token:)
      @url = url.to_s.chomp("/")
      @token = token
    end

    def ping = call(:Get, "/ping")
    def put_customer(snapshot) = call(:Put, "/customers/:external_id", snapshot, external_id: snapshot.fetch(:external_id))
    def put_customers(snapshots) = call(:Post, "/customers/batch", { customers: snapshots }, read_timeout: BATCH_READ_TIMEOUT)
    def delete_customer(external_id) = call(:Delete, "/customers/:external_id", external_id: external_id)
    def post_events(events) = call(:Post, "/events", { events: events })
    def post_alert(alert) = call(:Post, "/alerts", alert)
    def resolve_alert(key) = call(:Post, "/alerts/resolve", { key: key })
    def put_campaign(key, facts) = call(:Put, "/campaigns/:key", facts, key: key)
    def post_results(results) = call(:Post, "/results", { results: results })
    def post_totals(key, counts) = call(:Post, "/campaigns/:key/totals", counts, key: key)
    def start_sync = call(:Post, "/syncs", {})
    def finish_sync(id) = call(:Post, "/syncs/:id/finish", {}, id: id)

    def inspect
      "#<#{self.class} url=#{@url.inspect}>"
    end

    private

      # `route` stands in the errors in place of the path, which holds the id of a customer
      # or the key of a campaign.
      def call(verb, route, body = nil, read_timeout: READ_TIMEOUT, **ids)
        name = "#{verb.to_s.upcase} #{route}"
        path = ids.reduce(route) { |result, (key, id)| result.sub(":#{key}") { ERB::Util.url_encode(id.to_s) } }
        read(name, perform(name, verb, URI("#{@url}#{path}"), body, read_timeout))
      end

      def perform(name, verb, uri, body, read_timeout)
        request = Net::HTTP.const_get(verb).new(uri)
        request["Authorization"] = "Bearer #{@token}"
        request["Accept"] = "application/json"
        request["User-Agent"] = "matriarch-client/#{VERSION}"
        if body
          request["Content-Type"] = "application/json"
          request.body = JSON.generate(body)
        end

        # The jobs try again, so Net::HTTP must not do it too.
        Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", max_retries: 0,
          open_timeout: OPEN_TIMEOUT, read_timeout: read_timeout, write_timeout: READ_TIMEOUT) { |http| http.request(request) }
      rescue *NETWORK_ERRORS => error
        raise Unavailable, "The hub did not answer #{name} (#{error.class})"
      end

      def read(name, response)
        status = response.code.to_i
        case status
        when 200..299
          response.body.present? ? JSON.parse(response.body) : {}
        when 429, 500..599
          raise Unavailable.new("The hub answered #{name} with #{status}", retry_after: retry_after(response))
        else
          raise refusal(name, status, response.body)
        end
      rescue JSON::ParserError
        raise Unavailable, "The hub answered #{name} with #{status} and no JSON", cause: nil
      end

      # Keeps the code and the names of the fields. The message of the hub can hold personal data.
      def refusal(name, status, body)
        error = parse_error(body)
        code = error["code"].to_s[/\A[\w.-]{1,60}\z/]
        fields = error["fields"].is_a?(Hash) ? error["fields"].keys : Array(error["fields"]).grep(String)
        fields = fields.grep(/\A[\w.\[\]-]{1,60}\z/)
        detail = [ code, *fields ].compact.join(", ")
        Refused.new("The hub refused #{name} with #{status}#{" (#{detail})" if detail.present?}",
          status: status, code: code, fields: fields)
      end

      def parse_error(body)
        parsed = JSON.parse(body.to_s)
        error = parsed["error"] if parsed.is_a?(Hash)
        error.is_a?(Hash) ? error : {}
      rescue JSON::ParserError
        {}
      end

      # The header has a number of seconds or an HTTP date.
      def retry_after(response)
        value = response["Retry-After"] or return
        value.match?(/\A\d+\z/) ? value.to_i : [ Time.httpdate(value) - Time.now, 0 ].max
      rescue ArgumentError
        nil
      end
  end
end
