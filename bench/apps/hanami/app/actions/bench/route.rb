# frozen_string_literal: true

module HanamiBench
  module Actions
    module Bench
      # Any of the 10,000 routes of routes_10k.
      class Route < HanamiBench::Action
        def handle(request, response)
          values = request.params.to_h.values_at(:p1, :p2, :p3, :p4)
          response.format = :txt
          response.body = ReferenceApp.route_body(request.env["PATH_INFO"], *values)
        end
      end
    end
  end
end
