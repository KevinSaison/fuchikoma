# frozen_string_literal: true

require "fileutils"
require "json"
require "open3"
require "rbconfig"
require_relative "apps"
require_relative "environment"
require_relative "load"
require_relative "servers"

module Bench
  # What a run does. +cpus+ maps "app", "load" and "upstream" to a CPU list for
  # taskset, or is empty. +workers+ and +threads+ are given to every application.
  Settings = Data.define(:runs, :scenarios, :workers, :threads, :cpus, :output)

  # Measures reference applications one scenario at a time. Every measurement
  # starts a new application process, checks that it answers the scenario as
  # specified, warms it up and measures it. The runs go round all applications
  # before they start again, so that a drifting machine does not favour one.
  #
  #   run = Bench::Run.new(apps: Bench::APPS.values, settings:, load: Bench::Load.new)
  #   run.call # => true when every application conformed and every measurement ran
  class Run
    PORT = 3000
    UPSTREAM_PORT = 9393
    BIN = File.expand_path("../../bin", __dir__)
    SCHEMA = 1

    # +ports+ are those of the application and of the upstream.
    def initialize(apps:, settings:, load:, out: $stdout, ports: [PORT, UPSTREAM_PORT])
      @port, @upstream_port = ports
      @apps = apps
      @settings = settings
      @load = load
      @console = Console.new(out)
      @results = []
      @broken = Set.new
    end

    # Returns true if nothing failed. Results are written after every measurement.
    def call
      FileUtils.mkdir_p(logs)
      @environment = Environment.capture(@load.version) # fails now, not after the first measurement, if wrk is missing
      with_upstream { measure_all }
      @console.summary(@results, File.join(@settings.output, "results.json"))
      @results.none? { |result| result.key?("error") }
    end

    private

    def with_upstream(&)
      port = @upstream_port.to_s
      Servers.run(@upstream_port, { "PORT" => port }, command("upstream", port, cpus: "upstream"),
                  log: File.join(logs, "upstream.log"), &)
    end

    def measure_all
      @settings.runs.times do |index|
        @apps.each { |app| @settings.scenarios.each { |scenario| measure(app, scenario, index + 1) } }
      end
    end

    def logs = File.join(@settings.output, "logs")

    def command(script, *, cpus: nil)
      list = @settings.cpus[cpus]
      [*(["taskset", "-c", list] if list), RbConfig.ruby, File.join(BIN, script), *]
    end

    def measure(app, scenario, index)
      return unless app.serves?(scenario)
      return if @broken.include?([app.name, scenario])

      entry = { "app" => app.name, "scenario" => scenario, "run" => index }
      @results << entry.merge(attempt(app, scenario, index))
      @console.result(@results.last)
      write
    end

    def attempt(app, scenario, index)
      url = "http://127.0.0.1:#{@port}"
      log = File.join(logs, "#{app.name}-#{scenario}-#{index}.log")
      Servers.run(@port, app_env(scenario), command("serve", app.name, cpus: "app"), log:) do |pid|
        conforms?(scenario, url) or return nonconforming(app, scenario)

        result = @load.measure(url, scenario)
        result.merge("rss_kb" => Servers.rss_kb(pid))
      end
    rescue Servers::Error, Bench::Error => e
      @broken << [app.name, scenario]
      { "error" => e.message }
    end

    def nonconforming(app, scenario)
      @broken << [app.name, scenario]
      { "error" => "does not answer #{scenario} as specified, see bench/bin/check" }
    end

    def app_env(scenario)
      {
        "PORT" => @port.to_s, "UPSTREAM_URL" => "http://127.0.0.1:#{@upstream_port}",
        "BENCH_WORKERS" => @settings.workers.to_s, "BENCH_THREADS" => @settings.threads.to_s,
        "BENCH_SCENARIO" => (scenario if scenario == "routes_10k")
      }
    end

    # The same check as bench/bin/check, run on every new process.
    def conforms?(scenario, url)
      env = { "UPSTREAM_URL" => "http://127.0.0.1:#{@upstream_port}" }
      _, status = Open3.capture2e(env, RbConfig.ruby, File.join(BIN, "check"), url, scenario)
      status.success?
    end

    def write
      document = { "schema" => SCHEMA, "environment" => @environment, "settings" => settings,
                   "gems" => @apps.to_h { |app| [app.name, locked(app)] },
                   "results" => @results }
      path = File.join(@settings.output, "results.json")
      File.write("#{path}.tmp", JSON.pretty_generate(document))
      File.rename("#{path}.tmp", path)
    end

    def locked(app) = Environment.locked_gems(File.join(app.directory, "Gemfile.lock"))

    def settings
      { "scenarios" => @settings.scenarios, "workers" => @settings.workers, "threads" => @settings.threads,
        "cpus" => @settings.cpus, "profiles" => PROFILES.transform_values(&:to_h), "yjit" => true }
    end
  end
end
