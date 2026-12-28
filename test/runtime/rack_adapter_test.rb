# frozen_string_literal: true

require "test_helper"
require "fuchikoma"
require "server_helper"
require "rack/lint"

class RackAdapterTest < Minitest::Test
  include ServerHelper

  HTTP = Fuchikoma::Runtime::HTTP
  CLOSE = "Host: a\r\nConnection: close\r\n\r\n"

  # A body that notes that it was closed.
  class Body
    attr_reader :closed

    def initialize(*parts, failing: false)
      @parts = parts
      @failing = failing
    end

    def each(&)
      @parts.each(&)
      raise KeyError if @failing
    end

    def close
      @closed = true
    end
  end

  def test_the_response_of_an_application
    body = Body.new("a", "b")
    app = ->(_) { [201, { "set-cookie" => %w[a=1 b=2], "rack.secret" => "x" }.merge(text), body] }
    response = get("/", app)

    assert_match %r{\AHTTP/1.1 201 Created\r\nset-cookie: a=1\r\nset-cookie: b=2\r\n}, response
    refute_includes response, "rack.secret"
    assert response.end_with?("content-length: 2\r\nconnection: close\r\n\r\nab")
    assert body.closed
  end

  def test_the_request_body_is_read_from_rack_input
    app = ->(env) { [200, text, [env["rack.input"].read]] }

    assert talk("POST / HTTP/1.1\r\nContent-Length: 2\r\n#{CLOSE}hi", app).end_with?("\r\n\r\nhi")
  end

  def test_a_body_is_closed_when_reading_it_fails
    body = Body.new("a", failing: true)
    failures = []

    assert get("/", ->(_) { [200, text, body] }, failures).start_with?("HTTP/1.1 500 ")
    assert body.closed
    assert_equal [["request", KeyError]], failures
  end

  def test_a_head_request_keeps_the_stated_length
    app = ->(_) { [200, { "content-length" => "42" }.merge(text), []] }

    assert_includes talk("HEAD / HTTP/1.1\r\n#{CLOSE}", app), "content-length: 42\r\n"
  end

  def test_a_streaming_body_is_sent_once_it_returns
    written = nil
    body = lambda do |stream|
      written = stream
      stream << "a"
      stream.write("b", "c")
      stream.flush
    end

    assert get("/", ->(_) { [200, text, body] }).end_with?("\r\n\r\nabc")
    assert_raises(IOError) { written.write("late") }
  end

  def test_an_application_must_answer_to_call
    assert_raises(ArgumentError) { HTTP::RackAdapter.new(:nope) }
  end

  private

  # A new Hash each time: the specification asks for unfrozen headers.
  def text
    { "content-type" => "text/plain" }
  end

  def get(path, app, failures = [])
    talk("GET #{path} HTTP/1.1\r\n#{CLOSE}", app, failures)
  end

  # The bytes that come back from the application, checked by Rack::Lint.
  def talk(bytes, app, failures = [])
    all = nil
    adapter = HTTP::RackAdapter.new(Rack::Lint.new(app))
    failures.concat(serving(HTTP::Handler.new(&adapter)) do |port|
      client = connect(port)
      client.write(bytes)
      all = client.read
    end)
    all
  end
end
