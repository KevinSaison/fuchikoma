# frozen_string_literal: true

require "test_helper"
require "fuchikoma"
require "server_helper"

class HttpHandlerTest < Minitest::Test
  include ServerHelper

  HTTP = Fuchikoma::Runtime::HTTP
  HEAD = "POST /p HTTP/1.1\r\nHost: a\r\nConnection: close\r\n"

  def test_a_request_is_answered_and_the_connection_closed
    exchange("#{HEAD}Content-Length: 2\r\n\r\nhi") do |response|
      assert response.start_with?("HTTP/1.1 200 OK\r\n")
      assert response.end_with?("connection: close\r\n\r\nPOST /p hi")
    end
  end

  def test_a_refused_request_does_not_reach_the_application
    failures = exchange("GET / HTTP/1.1\r\n\r\n") do |response|
      assert response.start_with?("HTTP/1.1 400 Bad Request\r\n")
    end

    assert_empty failures
  end

  def test_an_error_of_the_application_is_reported_and_answered
    failures = exchange("#{HEAD}\r\n", app: ->(_) { raise KeyError }) do |response|
      assert response.start_with?("HTTP/1.1 500 ")
    end

    assert_equal [["request", KeyError]], failures
  end

  def test_an_answer_that_cannot_be_written_is_an_error
    failures = exchange("#{HEAD}\r\n", app: ->(_) { [200, { "x" => "a\nb" }, []] }) do |response|
      assert response.start_with?("HTTP/1.1 500 ")
    end

    assert_equal [["request", ArgumentError]], failures
  end

  def test_100_continue_comes_before_the_body_is_sent
    serving(HTTP::Handler.new(&method(:echo_request))) do |port|
      client = connect(port)
      client.write("#{HEAD}Expect: 100-continue\r\nContent-Length: 2\r\n\r\n")

      assert_equal "HTTP/1.1 100 Continue\r\n", client.gets
      client.write("hi")

      assert client.read.end_with?("POST /p hi")
    end
  end

  def test_an_unknown_expectation_is_refused
    exchange("#{HEAD}Expect: magic\r\n\r\n") { |response| assert response.start_with?("HTTP/1.1 417 ") }
  end

  def test_a_client_can_read_the_refusal_of_a_body_it_is_still_sending
    exchange("#{HEAD}Content-Length: 2000000\r\n\r\n#{"a" * 200_000}") do |response|
      assert response.start_with?("HTTP/1.1 413 ")
    end
  end

  def test_a_slow_head_or_body_is_cut_off
    ["GET / HTTP/1.1\r\n", "#{HEAD}Content-Length: 2\r\n\r\na"].each do |bytes|
      exchange(bytes, limits: short_limits) { |response| assert response.start_with?("HTTP/1.1 408 ") }
    end
  end

  def test_a_silent_client_is_closed_without_an_answer
    failures = exchange("", limits: short_limits) { |response| assert_empty response }

    assert_empty failures
  end

  def test_a_client_that_leaves_is_not_a_failure
    failures = serving(HTTP::Handler.new(&method(:echo_request))) do |port|
      connect(port).tap { |client| client.write("GET / HT") }.close
      sleep(0.02)
    end

    assert_empty failures
  end

  def test_a_client_that_does_not_read_is_dropped
    app = ->(_) { [200, {}, ["z" * 20_000_000]] }
    serving(HTTP::Handler.new(short_limits, &app)) do |port|
      client = connect(port)
      client.write("#{HEAD}\r\n")
      sleep(0.3)

      assert_operator client.read.bytesize, :<, 20_000_000
    end
  end

  private

  def echo_request(request)
    [200, {}, ["#{request.request_method} #{request.path} #{request.body}"]]
  end

  def short_limits
    HTTP::Limits.new.tap do |limits|
      limits.idle_timeout = limits.header_timeout = 0.05
      limits.body_timeout = limits.write_timeout = 0.05
    end
  end

  # Sends the bytes, then gives all that came back.
  def exchange(bytes, app: method(:echo_request), limits: HTTP::Limits.new)
    serving(HTTP::Handler.new(limits, &app)) do |port|
      client = connect(port)
      client.write(bytes)
      yield client.read
    end
  end
end
