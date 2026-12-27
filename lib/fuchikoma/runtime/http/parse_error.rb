# frozen_string_literal: true

module Fuchikoma
  module Runtime
    module HTTP
      # A request that cannot be served, with the status that answers it. It
      # carries nothing the client sent.
      class ParseError < Error
        attr_reader :status

        def initialize(status)
          super("the request cannot be served (status #{status})")
          @status = status
        end
      end
    end
  end
end
