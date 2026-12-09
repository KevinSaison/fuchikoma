# frozen_string_literal: true

require "test_helper"
require_relative "../../bench/lib/bench/apps"

class BenchAppsTest < Minitest::Test
  def test_the_four_frameworks_of_the_roadmap
    assert_equal %w[rails rage roda hanami], Bench::APPS.keys
  end

  def test_every_application_has_a_gemfile_that_pins_its_framework
    Bench::APPS.each_value do |app|
      gemfile = File.read(File.join(app.directory, "Gemfile"))

      assert_match(/^gem "[\w-]+", "\d+\.\d+\.\d+(\.\d+)?"$/, gemfile, app.name)
      refute_match(/"[~<>]/, gemfile, app.name)
    end
  end

  def test_a_given_setting_wins_but_production_and_yjit_do_not
    env = Bench::APPS["roda"].env("BENCH_THREADS" => "9", "RACK_ENV" => "development", "OTHER" => "x")

    assert_equal "9", env["BENCH_THREADS"]
    assert_equal "production", env["RACK_ENV"]
    assert_equal "1", env["RUBY_YJIT_ENABLE"]
    refute env.key?("OTHER")
  end

  def test_the_gemfile_is_the_one_of_the_application
    app = Bench::APPS["hanami"]

    assert_equal File.join(app.directory, "Gemfile"), app.env["BUNDLE_GEMFILE"]
  end
end
