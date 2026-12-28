# frozen_string_literal: true

require "test_helper"
require "fuchikoma"

class HttpResponseTest < Minitest::Test
  Response = Fuchikoma::Runtime::HTTP::Response

  def test_the_bytes_of_a_response
    bytes = Response.serialize(200, { "Set-Cookie" => %w[a=1 b=2], "date" => "today" }, %w[hé llo])

    assert_equal "HTTP/1.1 200 OK\r\nset-cookie: a=1\r\nset-cookie: b=2\r\ndate: today\r\n" \
                 "content-length: 6\r\nconnection: close\r\n\r\nhéllo".b, bytes
  end

  def test_the_framing_belongs_to_fuchikoma
    headers = { "content-length" => "99", "connection" => "keep-alive", "transfer-encoding" => "chunked" }
    bytes = Response.serialize(200, headers, ["a"])

    assert_includes bytes, "content-length: 1\r\n"
    assert_includes bytes, "date: "
    refute_match(/99|keep-alive|chunked/, bytes)
  end

  def test_no_body_after_head_or_for_an_empty_status
    assert_match(/content-length: 3\r\n.*\r\n\r\n\z/m, Response.serialize(200, {}, ["abc"], head: true))
    assert_match "content-length: 7\r\n", Response.serialize(200, { "content-length" => "7" }, [], head: true)
    [204, 304].each do |status|
      bytes = Response.serialize(status, {}, ["abc"])

      refute_match(/content-length|abc/, bytes)
    end
  end

  def test_a_connection_that_stays_open_is_not_announced
    refute_includes Response.serialize(200, {}, ["a"], close: false), "connection:"
    assert_includes Response.serialize(200, {}, ["a"]), "connection: close\r\n"
  end

  def test_a_header_cannot_break_out_of_its_line
    [{ "x" => "a\r\nset-cookie: b" }, { "x" => "a\0" }, { "x\r\n" => "a" }, { "x y" => "a" }, { "x" => nil.to_a << 1 }]
      .each { |headers| assert_raises(ArgumentError) { Response.serialize(200, headers, []) } }
  end

  def test_the_message_of_a_refused_value_does_not_quote_it
    error = assert_raises(ArgumentError) { Response.serialize(200, { "x" => "secret\n" }, []) }

    refute_match "secret", error.message
  end

  def test_a_status_is_a_final_one
    [99, 100, 600, "200", nil].each do |status|
      assert_raises(ArgumentError) { Response.serialize(status, {}, []) }
    end
    assert Response.serialize(299, {}, []).start_with?("HTTP/1.1 299 \r\n")
  end
end
