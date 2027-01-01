# frozen_string_literal: true

require "time"

module Fuchikoma
  module Runtime
    module HTTP
      # Writes a response as bytes. Fuchikoma sets Content-Length and
      # Connection itself, and refuses a header that would break out of its
      # line.
      module Response
        REASONS = {
          200 => "OK", 201 => "Created", 202 => "Accepted", 204 => "No Content",
          301 => "Moved Permanently", 302 => "Found", 303 => "See Other", 304 => "Not Modified",
          307 => "Temporary Redirect", 308 => "Permanent Redirect",
          400 => "Bad Request", 401 => "Unauthorized", 403 => "Forbidden", 404 => "Not Found",
          405 => "Method Not Allowed", 408 => "Request Timeout", 409 => "Conflict",
          413 => "Content Too Large", 414 => "URI Too Long", 415 => "Unsupported Media Type",
          417 => "Expectation Failed", 422 => "Unprocessable Content", 429 => "Too Many Requests",
          431 => "Request Header Fields Too Large",
          500 => "Internal Server Error", 501 => "Not Implemented", 502 => "Bad Gateway",
          503 => "Service Unavailable", 505 => "HTTP Version Not Supported"
        }.freeze
        NAME = /\A[!#$%&'*+\-.^_`|~0-9A-Za-z]+\z/
        VALUE = /\A[\t -~\x80-\xFF]*\z/n
        OWNED = %w[connection content-length keep-alive proxy-connection te transfer-encoding upgrade].freeze
        BODILESS = [204, 304].freeze
        private_constant :REASONS, :NAME, :VALUE, :OWNED, :BODILESS

        class << self
          # The whole response. +body+ answers to +each+ with Strings. With
          # +head+, for a HEAD request, the body is left out. With +close+, the
          # response says that the connection closes after it.
          #
          # @example
          #   require "fuchikoma"
          #
          #   bytes = Fuchikoma::Runtime::HTTP::Response.serialize(200, {}, ["Hello"])
          #   bytes.end_with?("\r\n\r\nHello") # => true
          def serialize(status, headers, body, head: false, close: true)
            fields, content = prepare(status, headers, body, head: head)
            head_section(status, fields, close) << content
          end

          # The header fields of a response, checked and completed, and the
          # bytes that follow them, whatever the version of the protocol.
          #
          # @api private
          def prepare(status, headers, body, head: false)
            check_status(status)
            content = collect(body)
            fields = fields_of(headers)
            bodiless = BODILESS.include?(status)
            fields << ["content-length", length(content, head && headers)] unless bodiless
            [fields, head || bodiless ? "".b : content]
          end

          private

          def check_status(status)
            return if status.is_a?(Integer) && status.between?(200, 599)

            raise ArgumentError, "a response status is an Integer from 200 to 599"
          end

          def collect(body)
            content = String.new(encoding: Encoding::BINARY)
            body.each { |part| content << part.b }
            content
          end

          def fields_of(headers)
            fields = headers.flat_map do |name, values|
              raise ArgumentError, "a header name is not a token" unless NAME.match?(name)

              Array(values).map { |value| [name.downcase, checked(name, value)] }
            end
            fields.reject! { |name, _| OWNED.include?(name) }
            fields << ["date", Time.now.httpdate] unless fields.any? { |name, _| name == "date" }
            fields
          end

          # The value is not quoted: it could be a secret.
          def checked(name, value)
            return value if value.is_a?(String) && VALUE.match?(value.b)

            raise ArgumentError, "the value of the header #{name} is not one line of text"
          end

          def head_section(status, fields, close)
            bytes = "HTTP/1.1 #{status} #{REASONS[status]}\r\n".b
            fields.each { |name, value| bytes << name.to_s << ": " << value.to_s.b << "\r\n" }
            bytes << "connection: close\r\n" if close
            bytes << "\r\n"
          end

          # For HEAD, an application that sends no body may say the length the
          # body of a GET would have.
          def length(content, head_headers)
            stated = head_headers && content.empty? && head_headers.find { |name, _| name.casecmp?("content-length") }
            stated ? checked("content-length", stated.last.to_s) : content.bytesize.to_s
          end
        end
      end
    end
  end
end
