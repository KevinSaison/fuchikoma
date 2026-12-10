# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require_relative "../../bench/lib/bench/load"

class BenchLoadTest < Minitest::Test
  PROFILE = Bench::PROFILES.fetch("hello")

  def line(**change)
    raw = { "duration_us" => 2_000_000, "requests" => 1000, "bytes" => 5000,
            "errors" => { "connect" => 0, "read" => 0, "write" => 0, "status" => 0, "timeout" => 0 },
            "latency_us" => { "min" => 1, "mean" => 2, "stdev" => 1, "max" => 9, "p50" => 2, "p90" => 3,
                              "p99" => 5, "p999" => 8 } }.merge(change.transform_keys(&:to_s))
    "Running 2s test\nBENCH_JSON #{JSON.generate(raw)}\n"
  end

  def summarize(output) = Bench::Load.summarize(output, scenario: "hello", profile: PROFILE)

  # A wrk that prints +output+ and exits with +code+, and records its arguments.
  def with_fake_wrk(output, code: 0)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "wrk")
      File.write(path, fake_script(dir, output, code))
      File.chmod(0o755, path)
      yield path, File.join(dir, "calls")
    end
  end

  def fake_script(dir, output, code)
    <<~SH
      #!/bin/sh
      [ "$1" = "--version" ] && { echo "wrk 9.9.9 [fake]"; exit 0; }
      echo "$@" >> "#{dir}/calls"
      cat <<'TXT'
      #{output}
      TXT
      exit #{code}
    SH
  end

  def test_every_scenario_has_a_profile
    assert_equal Bench::PROFILES.keys.sort, %w[hello json routes_10k slow_upstream]
    assert_equal 1_000, Bench::PROFILES.fetch("slow_upstream").connections
  end

  def test_summary_computes_the_rate_from_the_measured_time
    result = summarize(line)

    assert_in_delta 500.0, result["requests_per_second"]
    assert_in_delta 2.0, result["seconds"]
    assert result["clean"]
    assert_equal 64, result["connections"]
  end

  def test_any_error_makes_the_run_not_clean
    Bench::ERROR_KINDS.each do |kind|
      errors = { "connect" => 0, "read" => 0, "write" => 0, "status" => 0, "timeout" => 0, kind => 1 }

      refute summarize(line(errors:))["clean"], kind
    end
  end

  def test_no_request_is_not_clean
    refute summarize(line(requests: 0))["clean"]
  end

  def test_output_without_the_result_line_is_an_error
    error = assert_raises(Bench::Error) { summarize("Running 2s test\nsocket error\n") }

    assert_match(/printed no result/, error.message)
  end

  def test_the_command_pins_wrk_only_when_asked
    plain = Bench::Load.new(wrk: "wrk", timeout: 7).command("http://x", "json", 5)
    pinned = Bench::Load.new(wrk: "wrk", cpus: "1-2").command("http://x", "json", 5)

    assert_equal %w[wrk -t2 -c64 -d5s --timeout 7s -s], plain.first(7)
    assert_equal %w[http://x -- json], plain.last(3)
    assert_equal %w[taskset -c 1-2 wrk], pinned.first(4)
  end

  def test_measure_rejects_an_unknown_scenario
    assert_raises(Bench::Error) { Bench::Load.new(wrk: "wrk").measure("http://x", "nope") }
  end

  def test_measure_warms_up_then_measures_and_keeps_only_the_second_result
    with_fake_wrk(line.chomp) do |wrk, calls|
      result = Bench::Load.new(wrk:, duration: 3, warmup: 1).measure("http://x", "hello")

      assert_equal 1000, result["requests"]
      assert_equal 1, result["warmup_seconds"]
      durations = File.readlines(calls).map { |call| call[/-d\d+s/] }
      assert_equal %w[-d1s -d3s], durations
    end
  end

  def test_no_warmup_means_a_single_run
    with_fake_wrk(line.chomp) do |wrk, calls|
      Bench::Load.new(wrk:, duration: 3, warmup: 0).measure("http://x", "hello")

      assert_equal 1, File.readlines(calls).size
    end
  end

  def test_a_failing_wrk_is_reported_with_its_last_output
    with_fake_wrk("boom", code: 3) do |wrk,|
      error = assert_raises(Bench::Error) { Bench::Load.new(wrk:, warmup: 0).measure("http://x", "hello") }

      assert_match(/wrk failed \(3\).*boom/m, error.message)
    end
  end

  def test_a_missing_wrk_is_reported
    load = Bench::Load.new(wrk: "/nonexistent/wrk", warmup: 0)

    assert_match(/install wrk/, assert_raises(Bench::Error) { load.version }.message)
    assert_match(/cannot run/, assert_raises(Bench::Error) { load.measure("http://x", "hello") }.message)
  end

  def test_version_is_the_first_line
    with_fake_wrk("") { |wrk,| assert_equal "wrk 9.9.9 [fake]", Bench::Load.new(wrk:).version }
  end
end
