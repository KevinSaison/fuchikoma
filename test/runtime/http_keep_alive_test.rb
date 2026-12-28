# frozen_string_literal: true

require "test_helper"
require "fuchikoma"
require "server_helper"

class HttpKeepAliveTest < Minitest::Test
  include ServerHelper

  HTTP = Fuchikoma::Runtime::HTTP
  ECHO = ->(request) { [200, {}, ["#{request.request_method} #{request.path} "]] }

  def test_a_connection_serves_one_request_after_the_other
    keep_alive do |client|
      %w[/1 /2 /3].each do |path|
        client.write(get(path))
        headers, body = response(client)

        assert_equal "GET #{path} ", body
        refute_includes headers, "connection: close"
      end
    end
  end

  def test_requests_sent_at_once_are_answered_in_order
    all = talk(get("/1") + get("/2") + get("/3", "Connection: close"))

    assert_equal ["GET /1 ", "GET /2 ", "GET /3 "], all.scan(%r{GET /\d })
    assert_equal 1, all.scan("connection: close").size
  end

  def test_a_body_is_not_read_as_the_next_request
    inner = get("/inner")
    all = talk("POST /1 HTTP/1.1\r\nHost: a\r\nContent-Length: #{inner.bytesize}\r\n\r\n#{inner}" \
               "#{get("/2", "Connection: close")}")

    assert_equal 2, all.scan("HTTP/1.1 200").size
    assert all.end_with?("GET /2 ")
  end

  def test_a_client_that_asks_to_close_is_not_served_again
    all = talk(get("/1", "Connection: foo, CLOSE") + get("/2"))

    assert_equal 1, all.scan("HTTP/1.1").size
    assert_includes all, "connection: close"
  end

  def test_an_http_1_0_connection_closes_even_if_it_asks_to_stay
    all = talk("GET /1 HTTP/1.0\r\nConnection: keep-alive\r\n\r\n#{get("/2")}")

    assert_equal 1, all.scan("HTTP/1.1").size
    assert_includes all, "connection: close"
  end

  def test_the_application_can_close_the_connection
    app = ->(_) { [200, { "Connection" => "close" }, ["bye"]] }
    all = talk(get("/1") + get("/2"), app: app)

    assert_equal 1, all.scan("HTTP/1.1").size
    assert_equal 1, all.scan("connection: close").size
  end

  def test_the_last_request_of_a_connection_says_so
    all = talk(get("/1") + get("/2") + get("/3"), limits: limits(max_requests: 2))

    assert_equal 2, all.scan("HTTP/1.1 200").size
    assert_equal 1, all.scan("connection: close").size
  end

  def test_an_error_of_the_application_keeps_the_connection
    app = ->(request) { request.path == "/boom" ? raise(KeyError) : [200, {}, ["fine"]] }
    failures = serving(HTTP::Handler.new(&app)) do |port|
      client = connect(port)
      client.write(get("/boom") + get("/2", "Connection: close"))

      assert_equal %w[500 200], client.read.scan(%r{HTTP/1.1 (\d+)}).flatten
    end

    assert_equal [["request", KeyError]], failures
  end

  def test_nothing_is_served_after_a_refused_request
    smuggled = get("/smuggled")
    ["GET / HTTP/1.1\r\n\r\n",
     "POST / HTTP/1.1\r\nHost: a\r\nContent-Length: 4\r\nTransfer-Encoding: chunked\r\n\r\n0\r\n\r\n",
     "POST / HTTP/1.1\r\nHost: a\r\nTransfer-Encoding: chunked\r\n\r\n1\r\nabc\r\n0\r\n\r\n"].each do |bad|
      all = talk(get("/1") + bad + smuggled)

      assert_equal %w[200 400], all.scan(%r{HTTP/1.1 (\d+)}).flatten, bad
      refute_includes all, "smuggled"
    end
  end

  def test_an_idle_connection_is_closed_without_a_word
    failures = keep_alive(limits: limits(idle_timeout: 0.05)) do |client|
      client.write(get("/1"))
      response(client)

      assert_empty client.read
    end

    assert_empty failures
  end

  def test_the_header_timeout_applies_to_a_later_request
    all = talk("#{get("/1")}GET /2 HTTP/1.1\r\n", limits: limits(header_timeout: 0.05))

    assert_equal %w[200 408], all.scan(%r{HTTP/1.1 (\d+)}).flatten
  end

  private

  def get(path, *lines)
    ["GET #{path} HTTP/1.1", "Host: a", *lines, "", ""].join("\r\n")
  end

  def limits(**values)
    HTTP::Limits.new.tap { |limits| values.each { |name, value| limits.public_send("#{name}=", value) } }
  end

  # Yields a client of a server, and gives the failures of its tasks.
  def keep_alive(app: ECHO, limits: HTTP::Limits.new)
    serving(HTTP::Handler.new(limits, &app)) { |port| yield connect(port) }
  end

  # Sends the bytes, then gives all that came back before the close.
  def talk(bytes, **)
    all = nil
    keep_alive(**) do |client|
      client.write(bytes)
      all = client.read
    end
    all
  end

  # One response, read by its length.
  def response(client)
    headers = client.gets("\r\n\r\n")
    [headers, client.read(Integer(headers[/content-length: (\d+)/, 1]))]
  end
end
