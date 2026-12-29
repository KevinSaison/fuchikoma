# frozen_string_literal: true

require "test_helper"
require "rbconfig"
require "socket"
require_relative "../../bench/lib/bench/apps"
require_relative "../../bench/lib/bench/checker"
require_relative "../../bench/lib/bench/servers"

# Starts the fuchikoma application of the harness, without its own bundle, and
# runs the check of bench/bin/check on it.
class BenchFuchikomaAppTest < Minitest::Test
  APP = Bench::APPS.fetch("fuchikoma")

  def test_it_answers_the_scenarios_it_serves
    failures = serving do |url|
      Bench::Client.open(url) do |client|
        checker = Bench::Checker.new(client)
        Bench::SCENARIOS.select { |scenario| APP.serves?(scenario.name) }.flat_map do |scenario|
          checker.failures(scenario)
        end
      end
    end

    assert_empty failures
  end

  private

  def serving
    port = TCPServer.open("127.0.0.1", 0) { |server| server.addr[1] }
    env = APP.env("PORT" => port.to_s).except("BUNDLE_GEMFILE")
    command = [RbConfig.ruby, *$LOAD_PATH.flat_map { |path| ["-I", path.to_s] }, File.join(APP.directory, "server.rb")]
    Bench::Servers.run(port, env, command) { yield "http://127.0.0.1:#{port}" }
  end
end
