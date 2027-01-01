# frozen_string_literal: true

require "ipaddr"

module Fuchikoma
  module Runtime
    module HTTP
      # Reads the request line and the header section, as RFC 9112 writes them,
      # and refuses what it does not allow instead of repairing it.
      module Parser
        TOKEN = "[!#$%&'*+\\-.^_`|~0-9A-Za-z]+"
        REQUEST_LINE = %r{\A(#{TOKEN}) ([!-~]+) HTTP/(\d)\.(\d)\z}n
        # No space before the colon, and no line that continues the one before.
        FIELD_LINE = /\A(#{TOKEN}):([\t -~\x80-\xFF]*)\z/n
        ABSOLUTE = %r{\Ahttps?://([^/?]+)(.*)\z}ni
        # A host name, an IPv4 address or a bracketed IPv6 one, and a port, as
        # RFC 3986 writes them.
        AUTHORITY = /\A(?:\[(?<ipv6>[0-9A-Fa-f:.]+)\]|(?:%\h\h|[A-Za-z0-9\-._~!$&'()*+,;=])*)(?::\d*)?\z/n
        private_constant :TOKEN, :REQUEST_LINE, :FIELD_LINE, :ABSOLUTE, :AUTHORITY

        class << self
          # A Request without its body.
          def head(reader, limits)
            method, target, version = request_line(reader, limits)
            headers = fields(reader, limits)
            path, query, authority = split_target(method, target)
            check_host(headers, version)
            headers["host"] = authority if authority
            Request.new(request_method: method, path: path, query: query, version: version,
                        headers: headers, body: "", remote_address: nil, local_address: nil)
          end

          # The header or trailer lines, up to the empty one.
          def fields(reader, limits)
            headers = _ = {}
            left = limits.max_header_bytes
            count = 0
            until (line = reader.line(left, too_long: 431)).empty?
              left -= line.bytesize + 2
              raise ParseError, 431 if left.negative? || (count += 1) > limits.max_headers

              add_field(headers, line)
            end
            headers
          end

          # Whether +value+ can name a host and a port.
          #
          # @api private
          def authority?(value)
            match = AUTHORITY.match(value)
            return false unless match

            address = match[:ipv6]
            !address || IPAddr.new(address.to_s).ipv6?
          rescue IPAddr::Error
            false
          end

          private

          def request_line(reader, limits)
            line = reader.line(limits.max_request_line, too_long: 414)
            # One empty line before the request line is ignored.
            line = reader.line(limits.max_request_line, too_long: 414) if line.empty?
            match = REQUEST_LINE.match(line) or raise ParseError, 400
            raise ParseError, 505 unless match[3] == "1"

            [match[1].to_s, match[2].to_s, match[4] == "0" ? "1.0" : "1.1"]
          end

          def add_field(headers, line)
            match = FIELD_LINE.match(line) or raise ParseError, 400
            name = match[1].to_s.downcase
            value = match[2].to_s.strip
            earlier = headers[name]
            # Two of these could be read differently by two servers.
            raise ParseError, 400 if earlier && %w[host content-length].include?(name)

            headers[name] = earlier ? join(name, earlier, value) : value
          end

          def join(name, earlier, value)
            "#{earlier}#{name == "cookie" ? "; " : ", "}#{value}"
          end

          # The path, the query and, for a target that names one, the authority.
          def split_target(method, target)
            raise ParseError, 501 if method == "CONNECT"
            raise ParseError, 400 if target.include?("#")
            return ["*", "", nil] if target == "*" && method == "OPTIONS"
            return absolute_target(target) unless target.start_with?("/")

            path, query = path_and_query(target)
            [path, query, nil]
          end

          def absolute_target(target)
            match = ABSOLUTE.match(target) or raise ParseError, 400
            authority = match[1].to_s
            raise ParseError, 400 unless authority?(authority)

            rest = match[2].to_s
            rest = "/#{rest}" unless rest.start_with?("/")
            path, query = path_and_query(rest)
            [path, query, authority]
          end

          def path_and_query(target)
            path, _, query = target.partition("?")
            [path.to_s, query.to_s]
          end

          def check_host(headers, version)
            host = headers["host"]
            raise ParseError, 400 if host.nil? && version == "1.1"
            raise ParseError, 400 if host && !authority?(host)
          end
        end
      end
    end
  end
end
