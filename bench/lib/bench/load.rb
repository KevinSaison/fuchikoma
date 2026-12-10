# frozen_string_literal: true

require "json"
require "open3"
require "rbconfig"

module Bench
  # How hard one scenario is pushed.
  Profile = Data.define(:connections, :threads)

  # Connections are kept open for the whole run (closed loop). The slow upstream
  # scenario holds many requests at once, the others measure raw throughput.
  PROFILES = {
    "hello" => Profile.new(connections: 64, threads: 2),
    "json" => Profile.new(connections: 64, threads: 2),
    "slow_upstream" => Profile.new(connections: 1_000, threads: 2),
    "routes_10k" => Profile.new(connections: 64, threads: 2)
  }.freeze

  # The error counters of wrk. A run with any of them above zero is not clean.
  ERROR_KINDS = %w[connect read write status timeout].freeze

  # Runs wrk against a URL and returns what it measured.
  #
  #   load = Bench::Load.new(wrk: "wrk", duration: 30, warmup: 10, timeout: 10)
  #   load.measure("http://127.0.0.1:3000", "hello")["requests_per_second"] # => 51_000.2
  class Load
    SCRIPT = File.expand_path("../../load/load.lua", __dir__)

    # +cpus+ pins wrk to those CPUs, as `taskset -c` writes them, such as "1" or "2-3".
    def initialize(wrk: ENV.fetch("WRK", "wrk"), duration: 30, warmup: 10, timeout: 10, cpus: nil)
      @wrk = wrk
      @duration = duration
      @warmup = warmup
      @timeout = timeout
      @cpus = cpus
    end

    # The first line of `wrk --version`.
    def version
      output, = Open3.capture2e(@wrk, "--version")
      output.lines.first.to_s.strip
    rescue SystemCallError
      raise Error, "cannot run #{@wrk}: install wrk or set WRK"
    end

    # The wrk command line, as an array.
    def command(url, scenario, seconds, profile = PROFILES.fetch(scenario))
      pin = @cpus ? ["taskset", "-c", @cpus.to_s] : []
      [*pin, @wrk, "-t#{profile.threads}", "-c#{profile.connections}", "-d#{seconds}s",
       "--timeout", "#{@timeout}s", "-s", SCRIPT, url, "--", scenario]
    end

    # Warms up, then measures. The warm-up is thrown away.
    def measure(url, scenario)
      raise Error, "unknown scenario #{scenario}" unless PROFILES.key?(scenario)

      execute(command(url, scenario, @warmup)) if @warmup.positive?
      profile = PROFILES.fetch(scenario)
      result = self.class.summarize(execute(command(url, scenario, @duration)), scenario:, profile:)
      result.merge("warmup_seconds" => @warmup)
    end

    # Turns the BENCH_JSON line of wrk into a Hash with the rate and a verdict.
    def self.summarize(output, scenario:, profile:)
      line = output.lines.reverse.find { |text| text.start_with?("BENCH_JSON ") } or
        raise Error, "wrk printed no result:\n#{output.lines.last(10).join}"
      raw = JSON.parse(line.delete_prefix("BENCH_JSON "))
      measured(raw).merge("scenario" => scenario, "connections" => profile.connections,
                          "threads" => profile.threads, "clean" => clean?(raw))
    end

    def self.measured(raw)
      seconds = raw.fetch("duration_us") / 1_000_000.0
      requests = raw.fetch("requests")
      { "seconds" => seconds.round(3), "requests" => requests, "bytes" => raw.fetch("bytes"),
        "requests_per_second" => (requests / seconds).round(1),
        "latency_us" => raw.fetch("latency_us"), "errors" => raw.fetch("errors") }
    end

    # True when wrk saw no error of any kind and answered at least one request.
    def self.clean?(raw)
      ERROR_KINDS.all? { |kind| raw.fetch("errors").fetch(kind).zero? } && raw.fetch("requests").positive?
    end

    private

    def execute(command)
      output, status = Open3.capture2e(*command)
      raise Error, "wrk failed (#{status.exitstatus}):\n#{output.lines.last(10).join}" unless status.success?

      output
    rescue SystemCallError => e
      raise Error, "cannot run #{command.first}: #{e.message}"
    end
  end

  # Raised when the load generator cannot run or its output cannot be read.
  class Error < StandardError; end
end
