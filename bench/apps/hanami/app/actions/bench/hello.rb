# frozen_string_literal: true

module HanamiBench
  module Actions
    module Bench
      # GET /hello
      class Hello < HanamiBench::Action
        def handle(_request, response)
          response.format = :txt
          response.body = "Hello, World!"
        end
      end
    end
  end
end
