# frozen_string_literal: true

require "test_helper"
require_relative "../../bench/lib/bench/checker"

class BenchCheckerTest < Minitest::Test
  # A conforming application, in memory. +change+ alters every 200 response.
  class FakeApp
    attr_reader :serial

    def initialize(**change)
      @change = change
      @serial = 0
    end

    # What the checker gets when it calls the upstream itself.
    def next_serial = @serial += 1

    def call(path)
      case path
      when "/hello" then reply("text/plain", "Hello, World!")
      when %r{\A/json/(\d+)\z} then reply("application/json", items(Integer(Regexp.last_match(1))))
      when %r{\A/slow/(\d+)\z} then slow(Regexp.last_match(1))
      when %r{\A(?:/[a-j]/\d+){4}\z} then route(path.split("/").drop(1))
      else Bench::Response.new(status: 404, content_type: "text/plain", content_encoding: nil, body: "", seconds: 0)
      end
    end

    private

    def reply(content_type, body, seconds: 0)
      Bench::Response.new(status: 200, content_type:, content_encoding: nil, body:, seconds:).with(**@change)
    end

    def items(seed)
      rows = (seed...(seed + 20)).map do |id|
        { id:, name: "item-#{id}", active: id.even?, price_cents: id * 100 }
      end
      JSON.generate(items: rows)
    end

    def slow(id) = reply("application/json", JSON.generate(id:, serial: @serial += 1), seconds: 0.2)

    def route(segments)
      prefixes, values = segments.each_slice(2).to_a.transpose
      reply("text/plain", [prefixes.join, *values].join("-"))
    end
  end

  def test_a_conforming_application_passes_every_scenario
    Bench::SCENARIOS.each do |scenario|
      app = FakeApp.new

      assert_empty check(app, scenario, upstream: app.method(:next_serial)), scenario.name
    end
  end

  def test_reports_a_wrong_status_content_type_body_or_compression
    changes = { status: 500, content_type: "text/html", body: "Hello", content_encoding: "gzip" }

    changes.each do |attribute, value|
      assert_equal 1, check(FakeApp.new(attribute => value), Bench::SCENARIOS[0]).size, attribute.to_s
    end
  end

  def test_reports_an_application_that_does_not_wait_for_the_upstream
    found = check(FakeApp.new(seconds: 0.01), Bench::SlowUpstream.new)

    assert_includes found.first, "before the upstream delay"
  end

  def test_reports_a_cached_upstream_response
    app = FakeApp.new
    cache = {}
    cached = ->(path) { cache[path] ||= app.call(path) }

    assert_includes check(cached, Bench::SlowUpstream.new, upstream: app.method(:next_serial)).join, "cached"
  end

  def test_reports_an_application_that_never_calls_the_upstream
    upstream = FakeApp.new
    found = check(FakeApp.new, Bench::SlowUpstream.new, upstream: upstream.method(:next_serial))

    assert_includes found.join, "not called"
  end

  def test_reports_a_failure_on_a_repeated_request
    app = FakeApp.new
    seen = Hash.new(0)
    flaky = ->(path) { (seen[path] += 1) > 1 ? app.call("/boom") : app.call(path) }

    assert_includes check(flaky, Bench::SlowUpstream.new).join, "status 404"
  end

  def test_reports_a_number_of_the_wrong_type
    app = FakeApp.new
    floats = ->(path) { app.call(path).then { |r| r.with(body: r.body.gsub(/("price_cents":\d+)/, '\1.0')) } }

    refute_empty check(floats, Bench::JsonResponse.new)
  end

  def test_reports_invalid_json
    refute_empty check(FakeApp.new(body: "{"), Bench::JsonResponse.new)
    refute_empty check(FakeApp.new(body: "[]"), Bench::SlowUpstream.new)
  end

  def test_reports_a_route_that_should_not_exist
    app = FakeApp.new
    greedy = ->(path) { path == "/missing" ? app.call("/hello") : app.call(path) }

    assert_equal ["GET /missing: status 200, expected 404"], check(greedy, Bench::Hello.new)
  end

  private

  def check(app, scenario, upstream: nil) = Bench::Checker.new(app, upstream:).failures(scenario)
end
