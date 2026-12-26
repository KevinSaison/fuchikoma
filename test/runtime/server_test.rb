# frozen_string_literal: true

require "test_helper"
require "fuchikoma"
require "server_helper"

class ServerTest < Minitest::Test
  include ServerHelper

  def test_each_connection_has_its_own_fiber
    fibers = []
    serving(->(connection) { (fibers << Fiber.current) && echo(connection) }) do |port|
      clients = Array.new(3) { connect(port) }
      clients.each { |client| assert_equal "hi\n", ask(client) }
    end

    assert_equal 3, fibers.uniq.size
  end

  def test_each_request_has_its_own_fiber
    fibers = []
    handler = lambda do |connection|
      fibers << Fiber.current
      2.times { connection.request { fibers << Fiber.current } }
    end
    serving(handler) { |port| assert_nil connect(port).gets }

    assert_equal 3, fibers.uniq.size
  end

  def test_a_slow_connection_does_not_hold_back_the_others
    serving(method(:echo)) do |port|
      silent = connect(port)

      assert_equal "hi\n", ask(connect(port))
      silent.close
    end
  end

  def test_request_returns_the_finished_task
    values = []
    handler = lambda do |connection|
      task = connection.request { 42 }
      values << task.finished? << task.wait
    end
    serving(handler) { |port| assert_nil connect(port).gets }

    assert_equal [true, 42], values
  end

  def test_a_failed_request_is_reported_and_the_connection_goes_on
    handler = lambda do |connection|
      connection.request { raise KeyError }
      echo(connection)
    end
    failures = serving(handler) { |port| assert_equal "hi\n", ask(connect(port)) }

    assert_equal [["request", KeyError]], failures
  end

  def test_a_failed_connection_is_reported_closed_and_the_server_goes_on
    calls = 0
    handler = lambda do |connection|
      raise KeyError if (calls += 1) == 1

      echo(connection)
    end
    failures = serving(handler) do |port|
      assert_nil connect(port).gets
      assert_equal "hi\n", ask(connect(port))
    end

    assert_equal [["connection", KeyError]], failures
  end

  def test_no_connection_is_accepted_above_the_limit
    served = []
    serving(->(connection) { (served << :in) && echo(connection) }, max_connections: 2) do |port|
      first, _second, third = Array.new(3) { connect(port) }
      third.puts("hi")
      sleep(0.02)

      assert_equal 2, served.size
      first.close

      assert_equal "hi\n", third.gets
    end
  end
end
