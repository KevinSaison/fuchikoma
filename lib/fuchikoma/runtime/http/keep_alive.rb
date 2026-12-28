# frozen_string_literal: true

module Fuchikoma
  module Runtime
    module HTTP
      # Whether a connection stays open after a response, as RFC 9112 section
      # 9.3 lets either side decide. ADR 003 gives the choices made here.
      module KeepAlive
        class << self
          # What the client and the limits say. An HTTP/1.0 connection always
          # closes: its keep-alive is not supported.
          #
          # [served]  The number of requests read on the connection, this one
          #           included.
          def request?(request, served, limits)
            request.version == "1.1" && served < limits.max_requests && !close_asked?(request.headers["connection"])
          end

          # The application asks to close with a "connection" header that holds
          # "close". Response checks the headers themselves.
          def response?(headers)
            headers.none? do |name, value|
              name.to_s.casecmp?("connection") && [value].flatten.any? { |one| close_asked?(one.to_s) }
            end
          end

          private

          def close_asked?(value)
            !value.nil? && value.b.split(",").any? { |token| token.strip.casecmp?("close") }
          end
        end
      end
    end
  end
end
