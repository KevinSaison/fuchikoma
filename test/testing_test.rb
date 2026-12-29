# frozen_string_literal: true

require "test_helper"
require "socket"
require "fuchikoma/testing"

class TestingTest < Minitest::Test
  Runtime = Fuchikoma::Runtime

  def test_it_returns_the_value_of_the_block
    assert_equal(42, Fuchikoma::Testing.run { sleep(1) && 42 })
    assert_nil Fiber.scheduler
  end

  def test_the_same_seed_gives_the_same_order_of_tasks
    orders = (0...10).map { |seed| [order_of_tasks(seed), order_of_tasks(seed)] }

    orders.each { |first, second| assert_equal first, second }
    assert_operator orders.uniq.size, :>, 1
  end

  def test_the_seed_comes_from_the_environment
    with_seed("7") do
      assert_equal(7, Fuchikoma::Testing.run { Fiber.scheduler.seed })
    end
    with_seed(nil) do
      assert_equal(0, Fuchikoma::Testing.run { Fiber.scheduler.seed })
    end
  end

  def test_a_failing_run_says_its_seed
    _, errors = capture_io do
      assert_raises(KeyError) { Fuchikoma::Testing.run(seed: 3) { raise KeyError } }
    end

    assert_includes errors, "seed 3"
  end

  def test_the_error_of_a_task_fails_the_run
    capture_io do
      assert_raises(KeyError) { Fuchikoma::Testing.run { Runtime.spawn { raise KeyError } && sleep(1) } }
    end
  end

  def test_the_error_of_a_request_fails_the_run
    capture_io do
      assert_raises(KeyError) do
        Fuchikoma::Testing.run do
          listener = TCPServer.new("127.0.0.1", 0)
          server = Runtime::Server.new(listener) { raise KeyError }.start
          TCPSocket.open("127.0.0.1", listener.addr[1], &:read)
          server.stop
        end
      end
    end
  end

  def test_an_idle_connection_is_closed_without_the_wait
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    answer, seconds = Fuchikoma::Testing.run { answer_until_closed }

    assert_equal "HTTP/1.1 200 OK", answer.lines.first.chomp
    assert_in_delta Runtime::HTTP::Limits.new.idle_timeout, seconds, 1
    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 5
  end

  private

  def order_of_tasks(seed)
    order = []
    Fuchikoma::Testing.run(seed: seed) do
      4.times { |number| Runtime.spawn { (sleep(1) && order) << number } }
    end
    order
  end

  # Sends one request and reads until the server closes the idle connection.
  def answer_until_closed
    listener = TCPServer.new("127.0.0.1", 0)
    server = Runtime::Server.new(listener, &Runtime::HTTP::Handler.new { [200, {}, ["ok"]] }).start
    answer = TCPSocket.open("127.0.0.1", listener.addr[1]) do |client|
      client.write("GET / HTTP/1.1\r\nHost: localhost\r\n\r\n")
      client.read
    end
    server.stop
    [answer, Fiber.scheduler.now]
  end

  def with_seed(value)
    previous = ENV.fetch("FUCHIKOMA_SEED", nil)
    ENV["FUCHIKOMA_SEED"] = value
    yield
  ensure
    ENV["FUCHIKOMA_SEED"] = previous
  end
end
