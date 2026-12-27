# frozen_string_literal: true

module Matriarch
  # No message of these errors holds a token, a value of a customer or a text
  # of the hub, so each one can go to a log or an error tracker.
  class Error < StandardError; end

  # The hub cannot answer now: a timeout, a lost connection, 429 or 5xx.
  class Unavailable < Error
    attr_reader :retry_after

    def initialize(message, retry_after: nil)
      super(message)
      @retry_after = retry_after
    end
  end

  # The hub refused the call, so the same call again gives the same answer.
  class Refused < Error
    attr_reader :status, :code, :fields

    def initialize(message, status:, code: nil, fields: [])
      super(message)
      @status = status
      @code = code
      @fields = fields
    end
  end

  # A snapshot does not have the shape of the contract. `fields` names the wrong ones.
  class InvalidSnapshot < Error
    attr_reader :fields

    def initialize(problems)
      super("Wrong snapshot: #{problems.map { |field, problem| "#{field} #{problem}" }.join(", ")}")
      @fields = problems.keys
    end
  end
end
