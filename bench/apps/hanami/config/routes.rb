# frozen_string_literal: true

module HanamiBench
  # The routes of the four scenarios.
  class Routes < Hanami::Routes
    get "/hello", to: "bench.hello"
    get "/json/:seed", to: "bench.items"
    get "/slow/:id", to: "bench.slow"

    Bench::Routes.new.patterns.each { |pattern| get pattern, to: "bench.route" } if ReferenceApp.routes_scenario?
  end
end
