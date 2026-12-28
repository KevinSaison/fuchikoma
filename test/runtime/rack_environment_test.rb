# frozen_string_literal: true

require "test_helper"
require "fuchikoma"
require "http_helper"
require "socket"

class RackEnvironmentTest < Minitest::Test
  include HttpHelper

  def test_the_variables_of_a_request
    env = environment(post("hi", "Content-Length: 2", "Content-Type: a/b", "X-A: 1"))
    expected = { "REQUEST_METHOD" => "POST", "SCRIPT_NAME" => "", "PATH_INFO" => "/", "QUERY_STRING" => "",
                 "SERVER_PROTOCOL" => "HTTP/1.1", "SERVER_NAME" => "a", "CONTENT_TYPE" => "a/b",
                 "CONTENT_LENGTH" => "2", "HTTP_HOST" => "a", "HTTP_X_A" => "1", "rack.url_scheme" => "http" }

    assert_equal expected, env.except("rack.input", "rack.errors")
    assert_equal ["hi", Encoding::BINARY], [env["rack.input"].read, env["rack.input"].external_encoding]
  end

  def test_an_absent_body_is_still_binary
    env = environment(get)

    assert_equal Encoding::BINARY, env["rack.input"].external_encoding
    refute env.key?("CONTENT_LENGTH")
  end

  def test_a_chunked_body_has_its_decoded_length
    env = environment(post("2\r\nhi\r\n0\r\n\r\n", "Transfer-Encoding: chunked"))

    assert_equal "2", env["CONTENT_LENGTH"]
    refute env.key?("HTTP_TRANSFER_ENCODING")
  end

  def test_headers_that_could_mislead_are_dropped
    env = environment(get("Proxy: http://evil", "X_Forwarded_For: 6.6.6.6", "X-Forwarded-For: 1.1.1.1"))

    assert_equal "1.1.1.1", env["HTTP_X_FORWARDED_FOR"]
    refute env.key?("HTTP_PROXY")
  end

  def test_the_server_is_named_by_the_host_header
    env = environment("GET / HTTP/1.1\r\nHost: [::1]:81\r\n\r\n")

    assert_equal ["[::1]", "81"], env.values_at("SERVER_NAME", "SERVER_PORT")
  end

  def test_without_a_host_the_server_is_named_by_its_address
    local = Addrinfo.tcp("::1", 81)
    remote = Addrinfo.tcp("10.0.0.2", 5)
    env = environment("GET / HTTP/1.0\r\n\r\n", local_address: local, remote_address: remote)

    assert_equal ["[::1]", "81", "10.0.0.2"], env.values_at("SERVER_NAME", "SERVER_PORT", "REMOTE_ADDR")
  end

  def test_a_unix_socket_has_no_address_to_give
    address = Addrinfo.unix("/tmp/socket")
    env = environment("GET / HTTP/1.0\r\n\r\n", local_address: address, remote_address: address)

    assert_equal "localhost", env["SERVER_NAME"]
    refute env.key?("REMOTE_ADDR")
    refute env.key?("SERVER_PORT")
  end

  private

  def environment(bytes, **)
    HTTP::RackAdapter::Environment.build(parse(bytes).with(**))
  end
end
