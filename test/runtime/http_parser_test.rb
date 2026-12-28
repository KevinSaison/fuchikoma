# frozen_string_literal: true

require "test_helper"
require "fuchikoma"
require "http_helper"

class HttpParserTest < Minitest::Test
  include HttpHelper

  def test_the_parts_of_a_request
    request = parse(get("X-One:  a  ", "x-one: b", "Cookie: c=1", "Cookie: d=2", target: "/p%20q?x=1?y"))

    assert_equal ["GET", "/p%20q", "x=1?y", "1.1"], request.deconstruct.first(4)
    assert_equal({ "host" => "a", "x-one" => "a, b", "cookie" => "c=1; d=2" }, request.headers)
  end

  def test_an_absolute_target_replaces_the_host
    request = parse(get(target: "http://other:81?q=1"))

    assert_equal ["/", "q=1", "other:81"], [request.path, request.query, request.headers["host"]]
  end

  def test_what_is_accepted
    requests = [
      "\r\n#{get}", "GET / HTTP/1.0\r\n\r\n", "OPTIONS * HTTP/1.1\r\nHost: a\r\n\r\n",
      get.sub("Host: a", "Host: [::1]:8080")
    ]

    requests.each { |bytes| assert_equal :accepted, status_of(bytes), bytes.inspect }
  end

  # Each of these could be read otherwise by a server in front of this one.
  MALFORMED = [
    "\r\n\r\nGET / HTTP/1.1\r\nHost: a\r\n\r\n", "GET / HTTP/1.1\nHost: a\n\n",
    "GET  / HTTP/1.1\r\nHost: a\r\n\r\n", "GET /a b HTTP/1.1\r\nHost: a\r\n\r\n",
    "GET / http/1.1\r\nHost: a\r\n\r\n", "GET /#a HTTP/1.1\r\nHost: a\r\n\r\n",
    "GET * HTTP/1.1\r\nHost: a\r\n\r\n", "GET ftp://a/ HTTP/1.1\r\nHost: a\r\n\r\n",
    "GET http://u@b/ HTTP/1.1\r\nHost: a\r\n\r\n", "GET / HTTP/1.1\r\n\r\n",
    "GET / HTTP/1.1\r\nHost: a\r\nHost: a\r\n\r\n", "GET / HTTP/1.1\r\nHost: a b\r\n\r\n",
    "GET / HTTP/1.1\r\nHost: a\r\nX : y\r\n\r\n", "GET / HTTP/1.1\r\nHost: a\r\nX: y\r\n z\r\n\r\n",
    "GET / HTTP/1.1\r\n Host: a\r\n\r\n", "GET / HTTP/1.1\r\nHost: a\r\nX: y\rz\r\n\r\n",
    "GET / HTTP/1.1\r\nHost: a\r\nX: y\0z\r\n\r\n", "GET / HTTP/1.1\r\nHost: a\r\nno colon\r\n\r\n"
  ].freeze

  def test_what_is_refused_as_malformed
    MALFORMED.each { |bytes| assert_equal 400, status_of(bytes), bytes.inspect }
  end

  def test_what_is_not_served
    assert_equal 501, status_of("CONNECT a:1 HTTP/1.1\r\nHost: a\r\n\r\n")
    assert_equal 505, status_of("GET / HTTP/2.0\r\nHost: a\r\n\r\n")
  end

  def test_the_host_is_an_authority
    ["a%41:80", "[::1]", "127.0.0.1", "a_b.c~d", ":80"].each do |host|
      assert_equal :accepted, status_of("GET / HTTP/1.1\r\nHost: #{host}\r\n\r\n"), host
    end
    ["a%zz", "a%", "[1]", "[::g]", "a b"].each do |host|
      assert_equal 400, status_of("GET / HTTP/1.1\r\nHost: #{host}\r\n\r\n"), host
    end
  end

  def test_the_sizes_of_the_head_are_limited
    limits = tight_limits

    assert_equal 414, status_of(get(target: "/#{"a" * 20}"), limits)
    assert_equal 431, status_of(get("X: #{"a" * 20}"), limits)
    assert_equal 431, status_of(get("X: 1", "Y: 2"), limits)
    assert_equal :accepted, status_of(get("X: 1"), limits)
  end

  def test_a_line_without_end_is_refused_once_too_long
    assert_equal 414, status_of("GET /#{"a" * 9000}")
  end

  private

  def tight_limits
    HTTP::Limits.new.tap do |limits|
      limits.max_request_line = limits.max_header_bytes = 20
      limits.max_headers = 2
    end
  end
end
