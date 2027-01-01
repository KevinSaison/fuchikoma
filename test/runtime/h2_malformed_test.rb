# frozen_string_literal: true

require "test_helper"
require "fuchikoma"
require "h2_helper"

# What does not reach the application on HTTP/2.
class H2MalformedTest < Minitest::Test
  include H2Helper

  MALFORMED = [
    ["x-a", "1\r\nx-b: 2"], ["x-a", "nul\0"], ["x-a", " padded "], %w[connection close], %w[te gzip],
    %w[host other], %w[content-length 1x]
  ].freeze

  def test_malformed_fields_end_the_connection
    MALFORMED.each do |field|
      assert_equal PROTOCOL_ERROR, refusal_of(frame(:headers, flags: 5, stream: 1, payload: block(field))), field
    end
  end

  def test_an_upper_case_name_is_refused
    # Written by hand: the library lowers the names it encodes.
    literal = "\x00\x03X-A\x011".b

    assert_equal PROTOCOL_ERROR, refusal_of(frame(:headers, flags: 5, stream: 1, payload: block + literal))
  end

  def test_fields_without_the_pseudo_headers_are_refused_also_after_priority
    payload = ::HTTP2::Header::Compressor.new.encode([%w[foo bar]])
    bytes = frame(:priority, stream: 1, payload: [0, 16].pack("NC")) +
            frame(:headers, flags: 5, stream: 1, payload: payload)

    assert_equal PROTOCOL_ERROR, refusal_of(bytes)
  end

  def test_a_body_that_is_not_of_the_stated_length_is_refused
    head = frame(:headers, flags: 4, stream: 1, payload: block(%w[content-length 10], method: "POST"))

    assert_equal PROTOCOL_ERROR, refusal_of(head + frame(:data, flags: 1, stream: 1, payload: "ab"))
  end

  def test_trailers_that_do_not_end_the_stream_are_refused
    head = frame(:headers, flags: 4, stream: 1, payload: block(method: "POST"))
    trailers = frame(:headers, flags: 4, stream: 1, payload: ::HTTP2::Header::Compressor.new.encode([%w[x-t 1]]))

    assert_equal PROTOCOL_ERROR, refusal_of(head + trailers)
  end

  def test_sizes_that_are_too_large_are_answered
    h2(ECHO, limits: limits(max_body: 10, max_headers: 3, max_request_line: 30)) do |port|
      http = client(port)
      answers = too_large(http)
      http.read_until { answers.all?(&:done) }

      assert_equal [413, 413, 431, 414], answers.map(&:status)
    end
  end

  def test_the_bodies_of_all_streams_are_limited_together
    h2(ECHO, limits: limits(max_connection_body: 1_500)) do |port|
      http = client(port)
      first, second = %w[x y].map { |byte| http.request("/", method: "POST", body: byte * 1_000, finish: false).last }
      http.read_until { second.done }

      assert_equal 413, second.status
      refute first.done
    end
  end

  private

  def too_large(http)
    [
      http.request("/", method: "POST", body: "x" * 11),
      http.request("/", headers: [%w[content-length 11]], finish: false),
      http.request("/", headers: [%w[a 1], %w[b 2], %w[c 3], %w[d 4]]),
      http.request("/#{"a" * 40}")
    ].map(&:last)
  end
end
