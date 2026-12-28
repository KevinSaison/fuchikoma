# frozen_string_literal: true

require_relative "../settings"

module Fuchikoma
  module Runtime
    module HTTP
      # What one client may send, and how long it may take, reached through
      # +config.runtime.http+. ADR 002 gives the reasons for the defaults.
      #
      # [max_request_line]  Bytes, default 8,192. Above it: 414.
      # [max_header_bytes]  Bytes of all header lines, default 32,768. Above it:
      #                     431.
      # [max_headers]       Number of header lines, default 100. Above it: 431.
      # [max_body]          Bytes, default 1,048,576. Above it: 413.
      # [max_requests]      Requests on one connection, default 1,000. The last
      #                     response closes it.
      # [idle_timeout]      Seconds to send the first byte of a request, the
      #                     first or a later one, default 60.
      # [header_timeout]    Seconds to send the whole head after it, default 10.
      # [body_timeout]      Seconds to send the whole body, default 30.
      # [write_timeout]     Seconds to take each response, default 30.
      #
      # @example
      #   require "fuchikoma"
      #
      #   limits = Fuchikoma::Runtime::HTTP::Limits.new
      #   limits.max_body = 5 * 1024 * 1024
      #   limits.max_body # => 5242880
      class Limits
        include Settings

        attr_reader :max_request_line, :max_header_bytes, :max_headers, :max_body, :max_requests,
                    :idle_timeout, :header_timeout, :body_timeout, :write_timeout

        def initialize
          @max_request_line = 8_192
          @max_header_bytes = 32_768
          @max_headers = 100
          @max_body = 1_048_576
          @max_requests = 1_000
          @idle_timeout = 60.0
          @header_timeout = 10.0
          @body_timeout = 30.0
          @write_timeout = 30.0
        end

        def max_request_line=(value)
          @max_request_line = positive_integer(:max_request_line, value)
        end

        def max_header_bytes=(value)
          @max_header_bytes = positive_integer(:max_header_bytes, value)
        end

        def max_headers=(value)
          @max_headers = positive_integer(:max_headers, value)
        end

        def max_body=(value)
          @max_body = positive_integer(:max_body, value)
        end

        def max_requests=(value)
          @max_requests = positive_integer(:max_requests, value)
        end

        def idle_timeout=(value)
          @idle_timeout = seconds(:idle_timeout, value, zero: false)
        end

        def header_timeout=(value)
          @header_timeout = seconds(:header_timeout, value, zero: false)
        end

        def body_timeout=(value)
          @body_timeout = seconds(:body_timeout, value, zero: false)
        end

        def write_timeout=(value)
          @write_timeout = seconds(:write_timeout, value, zero: false)
        end

        private

        def section
          "runtime.http"
        end
      end
    end
  end
end
