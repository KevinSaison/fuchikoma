# frozen_string_literal: true

require "test_helper"
require "fuchikoma"
require "h2_helper"

# How an HTTP/2 connection and its streams end.
class H2ConnectionTest < Minitest::Test
  include H2Helper

  def test_the_last_request_of_a_connection_is_followed_by_goaway
    h2(ECHO, limits: limits(max_requests: 2)) do |port|
      http = client(port)
      answers = Array.new(2) { |n| http.request("/#{n}").last }
      http.read_until { false }

      assert_equal [200, 200], answers.map(&:status)
      assert_equal :no_error, http.goaway
    end
  end

  def test_connection_close_from_the_application_ends_the_connection
    h2(->(_) { [200, { "connection" => "close" }, ["bye"]] }) do |port|
      http = client(port)
      _, answer = http.request("/")
      http.read_until { false }

      assert_equal "bye", answer.body
      assert_equal :no_error, http.goaway
    end
  end

  def test_a_shutdown_answers_what_is_running_and_says_goaway
    h2(shutting_down) do |port|
      http = client(port)
      _, answer = http.request("/")
      http.read_until { false }

      assert_equal [200, 200_000, :no_error], [answer.status, answer.body.bytesize, http.goaway]
    end
  end

  def test_a_shutdown_closes_an_idle_connection_at_once
    h2(ECHO) do |port|
      http = client(port)
      _, answer = http.request("/")
      http.read_until { answer.done }
      Fuchikoma::Runtime.shutdown
      http.read_until { false }

      assert_equal :no_error, http.goaway
    end
  end

  def test_a_client_that_leaves_is_not_a_failure_and_cancels_the_request
    ended = []
    failures = h2(sleeping(ended)) do |port|
      socket = raw(port)
      socket.write(frame(:headers, flags: 5, stream: 1, payload: block(path: "/slow")))
      sleep(0.02)
      socket.close
      sleep(0.005) while ended.empty?

      assert_equal ["/slow"], ended
    end

    assert_empty failures
  end

  def test_a_stream_the_client_resets_cancels_its_request
    ended = []
    h2(sleeping(ended)) do |port|
      http = client(port)
      stream, = http.request("/slow")
      _, other = http.request("/other")
      sleep(0.01)
      stream.cancel
      http.read_until { other.done }

      assert_equal ["/slow", "/other"], ended
    end
  end

  private

  # An application that answers after it has asked the server to stop.
  def shutting_down
    lambda do |_|
      Fuchikoma::Runtime.shutdown
      sleep(0.05)
      [200, {}, ["x" * 200_000]]
    end
  end

  # An application that records the paths whose request has ended. /slow does not
  # end by itself, and /other is answered only once /slow has ended.
  def sleeping(ended)
    lambda do |request|
      sleep(5) if request.path == "/slow"
      sleep(0.005) until request.path == "/slow" || ended.include?("/slow")
      [200, {}, ["ok"]]
    ensure
      ended << request.path
    end
  end
end
