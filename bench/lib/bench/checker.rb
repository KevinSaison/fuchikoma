# frozen_string_literal: true

require "json"
require "net/http"
require_relative "scenarios"
require_relative "upstream"

module Bench
  # What the Checker looks at in a response.
  Response = Data.define(:status, :content_type, :content_encoding, :body, :seconds)

  # Fetches paths from a running application over one persistent connection.
  class Client
    # Yields a client connected to +base_url+.
    def self.open(base_url)
      uri = URI(base_url)
      # No retry: a dropped request must be reported, not repeated.
      options = { use_ssl: uri.scheme == "https", read_timeout: 10, max_retries: 0 }
      Net::HTTP.start(uri.host, uri.port, nil, **options) { |http| yield new(http) }
    end

    def initialize(http)
      @http = http
    end

    def call(path)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      response = @http.request(Net::HTTP::Get.new(path, "Accept-Encoding" => "identity"))
      seconds = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
      Response.new(status: response.code.to_i, content_type: response.content_type,
                   content_encoding: response["content-encoding"], body: response.body.to_s, seconds:)
    end
  end

  # Verifies that an application answers a scenario as specified. Frameworks are
  # compared only after they pass, so that they all do the same work.
  #
  #   Bench::Client.open("http://127.0.0.1:3000") do |client|
  #     Bench::Checker.new(client).failures(Bench::SCENARIOS.first) # => []
  #   end
  class Checker
    # +client+ is anything that maps a path to a Response with #call. +upstream+
    # returns the next serial of the slow upstream. Without it, slow_upstream
    # cannot tell whether the application really called the upstream.
    def initialize(client, upstream: nil, random: Random.new(1), delay: Upstream::DELAY)
      @client = client
      @upstream = upstream
      @random = random
      @delay = delay
    end

    # Messages describing what is wrong, empty when the application conforms.
    def failures(scenario)
      expectations = scenario.checks(@random)
      found = expectations.flat_map { |expectation| compare(scenario, expectation) }
      found.concat(missing(scenario))
      found.concat(upstream_call(scenario, expectations.first)) if scenario.is_a?(SlowUpstream)
      found
    end

    private

    def compare(scenario, expectation, response = @client.call(expectation.path))
      problems = header_problems(response, expectation)
      problems << "unexpected body #{response.body[0, 120].inspect}" unless body?(scenario, response, expectation)
      problems << "answered before the upstream delay" if early?(scenario, response)
      problems.map { |problem| "GET #{expectation.path}: #{problem}" }
    end

    def header_problems(response, expectation)
      problems = []
      problems << "status #{response.status}, expected 200" unless response.status == 200
      type = response.content_type
      problems << "content type #{type.inspect}" unless type == expectation.content_type
      problems << "compressed response" unless [nil, "identity"].include?(response.content_encoding)
      problems
    end

    def body?(scenario, response, expectation)
      return response.body == expectation.body if expectation.body.is_a?(String)

      actual = parse(response.body)
      return same?(actual, expectation.body) unless scenario.is_a?(SlowUpstream)

      actual.is_a?(Hash) && actual["serial"].is_a?(Integer) && same?(actual.except("serial"), expectation.body)
    end

    # Like ==, except that 5.0 is not 5. The order of keys does not matter.
    def same?(actual, expected) = JSON.generate(sorted(actual)) == JSON.generate(sorted(expected))

    def sorted(value)
      case value
      when Hash then value.sort.to_h { |key, nested| [key, sorted(nested)] }
      when Array then value.map { |nested| sorted(nested) }
      else value
      end
    end

    def parse(body)
      JSON.parse(body)
    rescue JSON::ParserError
      nil
    end

    def early?(scenario, response) = scenario.is_a?(SlowUpstream) && response.seconds < @delay

    def missing(scenario)
      scenario.missing_paths.filter_map do |path|
        status = @client.call(path).status
        "GET #{path}: status #{status}, expected 404" unless status == 404
      end
    end

    # Repeats a request between two calls of our own to the upstream: the serial
    # of the answer must fall between ours, or the application did not call it.
    def upstream_call(scenario, expectation)
      before = @upstream&.call
      response = @client.call(expectation.path)
      found = compare(scenario, expectation, response)
      return found unless @upstream && found.empty?
      return found if parse(response.body)["serial"].between?(before + 1, @upstream.call - 1)

      ["GET #{expectation.path}: the upstream was not called for this request (cached or made up)"]
    end
  end
end
