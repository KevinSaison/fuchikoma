# frozen_string_literal: true

require "test_helper"
require "fuchikoma"

class HttpLimitsTest < Minitest::Test
  def test_the_limits_of_an_application
    app = Fuchikoma::Application.new { |config| config.runtime.http.max_body = 10 }

    assert_equal 10, app.config.runtime.http.max_body
    app.config.freeze

    assert_raises(FrozenError) { app.config.runtime.http.max_body = 20 }
  end

  def test_the_defaults
    limits = Fuchikoma::Runtime::HTTP::Limits.new

    assert_equal [8_192, 32_768, 100, 1_048_576],
                 [limits.max_request_line, limits.max_header_bytes, limits.max_headers, limits.max_body]
    assert_equal [60.0, 10.0, 30.0, 30.0],
                 [limits.idle_timeout, limits.header_timeout, limits.body_timeout, limits.write_timeout]
    assert_equal 1_000, limits.max_requests
  end

  def test_a_wrong_value_is_refused
    limits = Fuchikoma::Runtime::HTTP::Limits.new

    error = assert_raises(Fuchikoma::ConfigurationError) { limits.max_body = 0 }
    assert_equal "runtime.http.max_body must be a positive Integer, got 0", error.message
    assert_raises(Fuchikoma::ConfigurationError) { limits.header_timeout = 0 }
    assert_equal 10.0, limits.header_timeout
    assert_raises(Fuchikoma::ConfigurationError) { limits.max_requests = 0 }
  end
end
