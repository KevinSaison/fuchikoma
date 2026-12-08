# frozen_string_literal: true

require "test_helper"
require_relative "../../bench/lib/bench/scenarios"

class BenchScenariosTest < Minitest::Test
  def test_the_four_scenarios_of_the_roadmap
    assert_equal %w[hello json slow_upstream routes_10k], Bench::SCENARIOS.map(&:name)
  end

  def test_there_are_ten_thousand_distinct_routes
    patterns = Bench::Routes.new.patterns

    assert_equal 10_000, patterns.uniq.size
    assert_equal "/a/:p1/a/:p2/a/:p3/a/:p4", patterns.first
    assert_equal "/j/:p1/j/:p2/j/:p3/j/:p4", patterns.last
  end

  def test_a_route_answers_with_its_prefixes_and_parameters
    expectation = Bench::Routes.new.expect(%w[a b c d], [1, 2, 3, 4])

    assert_equal "/a/1/b/2/c/3/d/4", expectation.path
    assert_equal "abcd-1-2-3-4", expectation.body
  end

  def test_the_same_seed_gives_the_same_requests
    Bench::SCENARIOS.each do |scenario|
      first, second = Array.new(2) { Random.new(42) }.map { |random| Array.new(3) { scenario.sample(random) } }

      assert_equal first, second, scenario.name
    end
  end
end
