# frozen_string_literal: true

# The work that is the same in every reference application, so that they differ
# only in how their framework receives a request and renders a response.

require "json"
require "net/http"
require_relative "../lib/bench/scenarios"

# Used by the four reference applications.
module ReferenceApp
  UPSTREAM = URI(ENV.fetch("UPSTREAM_URL", "http://127.0.0.1:9393"))

  class << self
    # True in the process that serves routes_10k, which declares the table.
    def routes_scenario? = ENV["BENCH_SCENARIO"] == "routes_10k"

    # The 20 records of the json scenario, built on every call.
    def items(seed)
      { items: Array.new(20) { |index| item(seed + index) } }
    end

    # Calls the slow upstream on a new connection, as every application does.
    def delayed(id)
      Net::HTTP.start(UPSTREAM.host, UPSTREAM.port, nil, max_retries: 0) do |http|
        response = http.get("/delay/#{id}")
        response.value # raises unless the upstream answered 2xx
        response.body
      end
    end

    # "abcd-1-2-3-4" for the path "/a/1/b/2/c/3/d/4" and the values 1 to 4.
    def route_body(path, *values)
      [path.split("/").values_at(1, 3, 5, 7).join, *values].join("-")
    end

    private

    def item(id) = { id:, name: "item-#{id}", active: id.even?, price_cents: id * 100 }
  end
end
