# frozen_string_literal: true

require "test_helper"
require "net/http"
require_relative "../../bench/lib/bench/upstream"

class BenchUpstreamTest < Minitest::Test
  DELAY = 0.05

  def setup
    @upstream = Bench::Upstream.new(port: 0, delay: DELAY)
    @thread = Thread.new { @upstream.run }
  end

  def teardown
    @upstream.stop
    @thread.join
  end

  def test_answers_after_the_delay_with_a_new_serial_each_time
    started = now
    first, second = Net::HTTP.start("127.0.0.1", @upstream.port, nil) do |http|
      Array.new(2) { JSON.parse(http.get("/delay/abc").body) }
    end

    assert_operator now - started, :>=, DELAY * 2
    assert_equal [{ "id" => "abc", "serial" => 1 }, { "id" => "abc", "serial" => 2 }], [first, second]
  end

  def test_waiting_requests_do_not_queue_behind_each_other
    started = now
    sockets = Array.new(100) { |index| send_request("GET /delay/#{index} HTTP/1.1\r\nConnection: close\r\n\r\n") }
    replies = sockets.map(&:read)

    assert_equal(100, replies.count { |reply| reply.start_with?("HTTP/1.1 200 OK") })
    assert_operator now - started, :<, DELAY * 20
  end

  def test_answers_pipelined_requests_in_order
    socket = send_request("GET /delay/x HTTP/1.1\r\n\r\nGET /delay/y HTTP/1.1\r\nConnection: close\r\n\r\n")

    assert_equal %w[x y], socket.read.scan(/"id":"(\w+)"/).flatten
  end

  def test_rejects_other_requests
    assert send_request("GET /delay/<script> HTTP/1.1\r\n\r\n").read.start_with?("HTTP/1.1 404")
    assert send_request("POST /delay/1 HTTP/1.1\r\n\r\n").read.start_with?("HTTP/1.1 404")
  end

  def test_drops_a_client_that_leaves_or_floods_and_keeps_serving
    send_request("GET /delay/gone HTTP/1.1\r\n\r\n").close
    flood = send_request("x" * (Bench::Upstream::MAX_HEAD + 1))

    assert_empty read_or_reset(flood)
    assert_includes send_request("GET /delay/ok HTTP/1.0\r\n\r\n").read, '"id":"ok"'
  end

  def test_can_be_stopped_twice
    @upstream.stop
    @thread.join
    @upstream.stop
  end

  private

  def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)

  def send_request(text)
    TCPSocket.new("127.0.0.1", @upstream.port).tap { |socket| socket.write(text) }
  end

  def read_or_reset(socket)
    socket.read
  rescue Errno::ECONNRESET
    ""
  end
end
