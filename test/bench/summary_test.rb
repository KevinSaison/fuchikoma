# frozen_string_literal: true

require "test_helper"
require_relative "../../bench/lib/bench/summary"

class BenchSummaryTest < Minitest::Test
  def entry(app, scenario, rate, **more)
    { "app" => app, "scenario" => scenario, "run" => 1, "requests_per_second" => rate, "clean" => true,
      "seconds" => 30.0, "latency_us" => { "p99" => 2_500 }, "rss_kb" => 102_400 }.merge(more)
  end

  def failure(app, scenario, message) = { "app" => app, "scenario" => scenario, "run" => 1, "error" => message }

  def summarize(*entries) = Bench::Summary.of({ "results" => entries })

  def test_the_median_is_the_middle_value_and_the_upper_one_for_an_even_count
    assert_equal 20, Bench::Summary.median([30, 10, 20])
    assert_equal 30, Bench::Summary.median([40, 10, 30, 20])
    assert_nil Bench::Summary.median([])
  end

  def test_a_row_holds_medians_and_the_range_of_the_runs
    row = summarize(entry("roda", "hello", 100.0), entry("roda", "hello", 300.0), entry("roda", "hello", 200.0))
          .fetch("hello").first

    assert_equal [3, 200.0, 100.0, 300.0], [row.runs, row.rps, row.rps_min, row.rps_max]
    assert_equal [0, nil, true], [row.failures, row.error, row.clean]
  end

  def test_latency_is_in_milliseconds_and_memory_in_megabytes
    row = summarize(entry("roda", "hello", 1.0)).fetch("hello").first

    assert_in_delta 2.5, row.p99_ms
    assert_in_delta 100.0, row.rss_mb
  end

  def test_applications_are_ordered_by_rate_and_failed_ones_come_last
    rows = summarize(entry("rails", "hello", 10.0), failure("hanami", "hello", "boom"), entry("rage", "hello", 90.0))
           .fetch("hello")

    assert_equal %w[rage rails hanami], rows.map(&:app)
    assert_equal [nil, 1, "boom"], rows.last.to_h.values_at(:rps, :failures, :error)
  end

  def test_a_pair_with_some_failures_keeps_its_good_runs
    row = summarize(entry("roda", "json", 50.0), failure("roda", "json", "timeout")).fetch("json").first

    assert_equal [1, 50.0, 1, "timeout"], [row.runs, row.rps, row.failures, row.error]
  end

  def test_one_error_counted_by_wrk_makes_the_row_not_clean
    rows = summarize(entry("roda", "hello", 1.0, "clean" => false), entry("roda", "hello", 1.0))

    refute rows.fetch("hello").first.clean
  end

  def test_scenarios_follow_the_profile_order_and_empty_ones_are_left_out
    result = summarize(entry("roda", "routes_10k", 1.0), entry("roda", "hello", 1.0))

    assert_equal %w[hello routes_10k], result.keys
  end
end
