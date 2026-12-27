# frozen_string_literal: true

require "test_helper"
require "fuchikoma"
require "http_helper"

class HttpBodyTest < Minitest::Test
  include HttpHelper

  CHUNKED = "Transfer-Encoding: chunked"

  def test_a_body_of_a_stated_length
    assert_equal "abc", parse(post("abcdef", "Content-Length: 3")).body
    assert_equal "", parse(post("", "Content-Length: 0")).body
  end

  def test_a_chunked_body_with_extensions_and_trailers
    body = "3;name=value\r\nabc\r\n2\r\nde\r\n0\r\nTrailer: 1\r\n\r\n"

    assert_equal "abcde", parse(post(body, "Transfer-Encoding: Chunked")).body
  end

  def test_a_length_left_in_doubt_is_refused
    [
      ["Content-Length: 1", "Content-Length: 1"], ["Content-Length: 1, 1"], ["Content-Length: +1"],
      ["Content-Length: -1"], ["Content-Length: 0x1"], ["Content-Length: 1", CHUNKED],
      ["Transfer-Encoding: chunked, gzip"]
    ].each { |lines| assert_equal 400, status_of(post("x", *lines)), lines.inspect }

    assert_equal 400, status_of("POST / HTTP/1.0\r\n#{CHUNKED}\r\n\r\n0\r\n\r\n")
  end

  def test_other_transfer_codings_are_not_implemented
    assert_equal 501, status_of(post("", "Transfer-Encoding: gzip, chunked"))
    assert_equal 501, status_of(post("", CHUNKED, CHUNKED))
  end

  def test_a_malformed_chunk_is_refused
    ["0x3\r\nabc\r\n0\r\n\r\n", "1\r\nabc\r\n0\r\n\r\n", "-1\r\n\r\n", "1\nx\n0\n\n"].each do |body|
      assert_equal 400, status_of(post(body, CHUNKED)), body.inspect
    end
  end

  def test_the_size_of_a_body_is_limited
    limits = HTTP::Limits.new.tap { |l| l.max_body = 4 }

    assert_equal 413, status_of(post("", "Content-Length: 5"), limits)
    assert_equal 413, status_of(post("3\r\nabc\r\n2\r\nde\r\n0\r\n\r\n", CHUNKED), limits)
    assert_equal 413, status_of(post("#{"f" * 16}\r\n", CHUNKED), limits)
  end

  def test_the_number_of_chunks_is_limited
    limits = HTTP::Limits.new.tap { |l| l.max_body = 64 * 100 }
    body = "#{"1\r\nx\r\n" * 1_125}0\r\n\r\n"

    assert_equal 413, status_of(post(body, CHUNKED), limits)
  end

  def test_the_extensions_of_all_chunks_are_limited
    limits = HTTP::Limits.new.tap { |l| l.max_header_bytes = 60 }
    body = "#{"1;abcdefghij\r\nx\r\n" * 6}0\r\n\r\n"

    assert_equal 400, status_of(post(body, CHUNKED), limits)
  end

  def test_a_body_cut_short_is_not_a_request
    assert_raises(EOFError) { parse(post("ab", "Content-Length: 3")) }
  end
end
