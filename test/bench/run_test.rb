# frozen_string_literal: true

require "test_helper"
require "stringio"
require "tmpdir"
require_relative "../../bench/lib/bench/run"

class BenchRunTest < Minitest::Test
  # Starts a listening process instead of a real application, and skips bin/check.
  class FakeRun < Bench::Run
    LISTEN = 'require "socket"; TCPServer.new("127.0.0.1", ENV.fetch("PORT").to_i); sleep'

    def command(script, *, cpus: nil)
      script == "serve" ? [RbConfig.ruby, "-e", LISTEN] : super
    end

    def conforms?(_scenario, _url) = true
  end

  # Answers like Bench::Load without wrk. A scenario in +failing+ raises.
  class FakeLoad
    attr_reader :measured

    def initialize(failing: [])
      @failing = failing
      @measured = []
    end

    def version = "wrk fake"

    def measure(_url, scenario)
      @measured << scenario
      raise Bench::Error, "wrk failed" if @failing.include?(scenario)

      { "scenario" => scenario, "requests_per_second" => 1000.0 + @measured.size, "clean" => true,
        "latency_us" => { "p99" => 2500 } }
    end
  end

  def free_port
    server = TCPServer.new("127.0.0.1", 0)
    server.addr[1].tap { server.close }
  end

  # +given+ may hold the class of the run as +klass+, and its +apps+.
  def execute(dir, load:, runs: 2, scenarios: %w[hello json], **given)
    settings = Bench::Settings.new(runs:, scenarios:, workers: 1, threads: 5, cpus: {}, output: dir)
    out = StringIO.new
    apps = given.fetch(:apps) { Bench::APPS.values_at("roda", "rage") }
    run = given.fetch(:klass, FakeRun).new(apps:, settings:, load:, out:, ports: [free_port, free_port])
    passed = run.call
    [passed, out.string, JSON.parse(File.read(File.join(dir, "results.json")))]
  end

  def test_runs_go_round_all_applications_before_they_start_again
    Dir.mktmpdir do |dir|
      passed, text, document = execute(dir, load: FakeLoad.new)
      order = document["results"].map { |result| result.values_at("run", "app", "scenario").join(" ") }

      assert passed
      assert_equal ["1 roda hello", "1 roda json", "1 rage hello", "1 rage json",
                    "2 roda hello", "2 roda json", "2 rage hello", "2 rage json"], order
      assert_match(%r{roda\s+hello\s+median \d+ requests/s over 2 run}, text)
      assert_includes text, "results:"
    end
  end

  def test_an_application_is_measured_only_on_the_scenarios_it_serves
    Dir.mktmpdir do |dir|
      load = FakeLoad.new
      apps = [Bench::APPS["fuchikoma"]]
      passed, _, document = execute(dir, load:, runs: 1, apps:)

      assert passed
      assert_equal %w[hello], load.measured
      assert_equal(%w[fuchikoma], document["results"].map { |result| result["app"] })
    end
  end

  def test_results_json_explains_the_environment
    Dir.mktmpdir do |dir|
      _, _, document = execute(dir, load: FakeLoad.new, runs: 1, scenarios: %w[hello])

      assert_equal %w[date commit ruby wrk kernel cpu_model cpu_count memory_kb container],
                   document["environment"].keys
      assert_equal "wrk fake", document["environment"]["wrk"]
      assert_equal 5, document["settings"]["threads"]
    end
  end

  def test_results_json_holds_the_gems_and_the_memory
    Dir.mktmpdir do |dir|
      _, _, document = execute(dir, load: FakeLoad.new, runs: 1, scenarios: %w[hello])

      assert_equal %w[rage roda], document["gems"].keys.sort
      assert_operator document["results"].first["rss_kb"], :>, 0
    end
  end

  def test_a_failed_measurement_is_recorded_skips_that_pair_and_fails_the_run
    Dir.mktmpdir do |dir|
      passed, text, document = execute(dir, load: FakeLoad.new(failing: %w[json]))
      failed = document["results"].select { |result| result.key?("error") }

      refute passed
      assert_equal %w[rage roda], failed.map { |result| result["app"] }.sort
      assert_equal 2, failed.size, "a pair that failed is not measured again"
      assert_includes text, "FAILED"
    end
  end

  def test_a_nonconforming_application_is_not_measured
    klass = Class.new(FakeRun) { def conforms?(*) = false }
    Dir.mktmpdir do |dir|
      load = FakeLoad.new
      passed, _, document = execute(dir, load:, runs: 1, scenarios: %w[hello], klass:)

      refute passed
      assert_empty load.measured
      assert_match(/does not answer hello/, document["results"].first["error"])
    end
  end

  def test_only_routes_10k_declares_its_routes
    Dir.mktmpdir do |dir|
      run = FakeRun.new(apps: [], settings: Bench::Settings.new(runs: 1, scenarios: [], workers: 2, threads: 3,
                                                                cpus: {}, output: dir),
                        load: FakeLoad.new)

      assert_nil run.send(:app_env, "hello")["BENCH_SCENARIO"]
      assert_equal "routes_10k", run.send(:app_env, "routes_10k")["BENCH_SCENARIO"]
      assert_equal %w[2 3], run.send(:app_env, "hello").values_at("BENCH_WORKERS", "BENCH_THREADS")
    end
  end

  def test_commands_are_pinned_per_role
    Dir.mktmpdir do |dir|
      settings = Bench::Settings.new(runs: 1, scenarios: [], workers: 1, threads: 5, cpus: { "app" => "0" },
                                     output: dir)
      run = Bench::Run.new(apps: [], settings:, load: FakeLoad.new)

      assert_equal %w[taskset -c 0], run.send(:command, "serve", "roda", cpus: "app").first(3)
      refute_equal "taskset", run.send(:command, "upstream", "1", cpus: "upstream").first
    end
  end

  def test_gems_are_read_from_the_lock_file
    Dir.mktmpdir do |dir|
      path = File.join(dir, "Gemfile.lock")
      File.write(path, "GEM\n  specs:\n    puma (8.1.4)\n      nio4r (~> 2.0)\n    nio4r (2.7.4)\n")

      assert_equal({ "puma" => "8.1.4", "nio4r" => "2.7.4" }, Bench::Environment.locked_gems(path))
      assert_empty Bench::Environment.locked_gems(File.join(dir, "missing"))
    end
  end
end
