# frozen_string_literal: true

module Matriarch
  class DeleteJob < Job
    def perform(external_id)
      hub.delete_customer(external_id)
    end
  end
end
