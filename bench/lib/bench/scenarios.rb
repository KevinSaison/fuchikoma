# frozen_string_literal: true

require "json"

module Bench
  # One request of a scenario and the response a conforming application gives.
  # A String +body+ is compared byte for byte, anything else as parsed JSON.
  Expectation = Data.define(:path, :content_type, :body)

  # GET /hello answers a constant plain text body.
  class Hello
    def name = "hello"

    def sample(_random) = Expectation.new(path: "/hello", content_type: "text/plain", body: "Hello, World!")

    def checks(random) = [sample(random)]

    def missing_paths = ["/missing"]
  end

  # GET /json/:seed builds 20 records from the seed and serializes them.
  class JsonResponse
    ITEMS = 20

    def name = "json"

    def sample(random) = expect(random.rand(1..1_000_000))

    def checks(random) = Array.new(5) { sample(random) }

    def missing_paths = ["/json"]

    private

    def expect(seed)
      items = Array.new(ITEMS) { |index| item(seed + index) }
      Expectation.new(path: "/json/#{seed}", content_type: "application/json", body: { "items" => items })
    end

    def item(id)
      { "id" => id, "name" => "item-#{id}", "active" => id.even?, "price_cents" => id * 100 }
    end
  end

  # GET /slow/:id calls GET /delay/:id on the upstream and relays its JSON.
  # The upstream adds a serial number, which the Checker verifies.
  class SlowUpstream
    def name = "slow_upstream"

    def sample(random)
      id = random.rand(1..1_000_000).to_s
      Expectation.new(path: "/slow/#{id}", content_type: "application/json", body: { "id" => id })
    end

    def checks(random) = Array.new(3) { sample(random) }

    def missing_paths = ["/slow"]
  end

  # The route shape of r10k (https://github.com/jeremyevans/r10k): ten prefixes
  # on each of four levels, each followed by a parameter, so 10,000 routes.
  #
  #   Bench::Routes.new.patterns.first # => "/a/:p1/a/:p2/a/:p3/a/:p4"
  class Routes
    PREFIXES = ("a".."j").to_a.freeze
    LEVELS = 4

    def name = "routes_10k"

    # Every combination of prefixes, in a stable order.
    def keys = PREFIXES.product(*Array.new(LEVELS - 1, PREFIXES))

    # The route table an application must declare.
    def patterns
      keys.map { |key| key.each_with_index.map { |prefix, level| "/#{prefix}/:p#{level + 1}" }.join }
    end

    # The route matched by +key+ with +values+ answers "abcd-1-2-3-4".
    def expect(key, values)
      path = key.zip(values).map { |prefix, value| "/#{prefix}/#{value}" }.join
      Expectation.new(path:, content_type: "text/plain", body: [key.join, *values].join("-"))
    end

    # A route drawn uniformly from the whole table.
    def sample(random) = expect(Array.new(LEVELS) { PREFIXES.sample(random:) }, values(random))

    # All 10,000 routes: a single missing or crossed route is a failure.
    def checks(random) = keys.map { |key| expect(key, values(random)) }

    def missing_paths = ["/a/1/a/1/a/1/a", "/a/1/a/1/a/1/k/1"]

    private

    def values(random) = Array.new(LEVELS) { random.rand(1..999_999) }
  end

  SCENARIOS = [Hello, JsonResponse, SlowUpstream, Routes].map { |scenario| scenario.new.freeze }.freeze
end
