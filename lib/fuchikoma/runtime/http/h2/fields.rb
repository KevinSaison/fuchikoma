# frozen_string_literal: true

module Fuchikoma
  module Runtime
    module HTTP
      module H2
        # The header fields of a request, checked as RFC 9113 section 8 asks.
        # What it calls malformed is refused, not repaired: the values end up in
        # the same places as those of an HTTP/1.1 request.
        module Fields
          NAME = /\A[!#$%&'*+\-.^_`|~0-9a-z]+\z/
          # No control character but the tab, and no space at either end.
          VALUE = /\A(?:[!-~\x80-\xFF](?:[\t -~\x80-\xFF]*[!-~\x80-\xFF])?)?\z/n
          TOKEN = /\A[!#$%&'*+\-.^_`|~0-9A-Za-z]+\z/
          PATH = %r{\A/[!-~]*\z}
          PSEUDO = %w[:method :scheme :authority :path].freeze
          # Fields about an HTTP/1.1 connection, which HTTP/2 does not allow.
          CONNECTION = %w[connection keep-alive proxy-connection transfer-encoding upgrade te].freeze
          LENGTH = /\A\d{1,18}\z/
          private_constant :NAME, :VALUE, :TOKEN, :PATH, :PSEUDO, :CONNECTION, :LENGTH

          class << self
            # A Request without its body, from [name, value] pairs. Raises
            # Refusal when they are malformed, and ParseError when they are
            # well formed and cannot be served.
            def request(pairs, limits)
              pseudo, headers = split(pairs, limits)
              method, path, query = request_line(pseudo, limits)
              check_authority(pseudo[":authority"].to_s, headers["host"])
              check_length(headers, limits)
              headers["host"] = pseudo[":authority"].to_s
              Request.new(request_method: method, path: path, query: query, version: "2",
                          headers: headers, body: "", remote_address: nil, local_address: nil)
            end

            # Trailer fields are checked like headers, and dropped.
            def check_trailers(pairs)
              pairs.each { |name, value| check_field(name.b, value.b) }
            end

            private

            def split(pairs, limits)
              # @type var pseudo: Hash[String, String]
              pseudo = {}
              # @type var headers: Hash[String, String]
              headers = {}
              count = 0
              pairs.each do |name, value|
                next add_pseudo(pseudo, name.b, value.b) if name.start_with?(":") && headers.empty?

                # A client may split its cookies in many fields, which make one header.
                count += 1 unless name == "cookie" && headers.key?(name)
                raise ParseError, 431 if count > limits.max_headers

                add(headers, name.b, value.b)
              end
              [pseudo, headers]
            end

            def add_pseudo(pseudo, name, value)
              raise Refusal, PROTOCOL_ERROR unless PSEUDO.include?(name) && !pseudo.key?(name) && VALUE.match?(value)

              pseudo[name] = value
            end

            def check_field(name, value)
              return if NAME.match?(name) && VALUE.match?(value) && !CONNECTION.include?(name)

              raise Refusal, PROTOCOL_ERROR
            end

            def add(headers, name, value)
              check_field(name, value)
              earlier = headers[name]
              raise Refusal, PROTOCOL_ERROR if earlier && %w[host content-length].include?(name)

              separator = name == "cookie" ? "; " : ", "
              headers[name] = earlier ? "#{earlier}#{separator}#{value}" : value
            end

            def request_line(pseudo, limits)
              method = pseudo[":method"].to_s
              path = pseudo[":path"].to_s
              check_request_line(method, pseudo[":scheme"].to_s, path, limits)
              path, _, query = path.partition("?")
              [method, path.to_s, query.to_s]
            end

            def check_request_line(method, scheme, path, limits)
              raise Refusal, PROTOCOL_ERROR unless TOKEN.match?(method) && %w[http https].include?(scheme)
              raise ParseError, 414 if method.bytesize + path.bytesize > limits.max_request_line
              raise Refusal, PROTOCOL_ERROR unless target?(method, path)
            end

            def target?(method, path)
              return method == "OPTIONS" if path == "*"

              PATH.match?(path) && !path.include?("#")
            end

            def check_authority(authority, host)
              raise Refusal, PROTOCOL_ERROR if authority.empty? || !Parser.authority?(authority)
              # A server in front could route on the one and this one on the other.
              raise Refusal, PROTOCOL_ERROR if host && !host.casecmp?(authority)
            end

            def check_length(headers, limits)
              length = headers["content-length"]
              return unless length
              raise Refusal, PROTOCOL_ERROR unless LENGTH.match?(length)
              raise ParseError, 413 if length.to_i > limits.max_body
            end
          end
        end
      end
    end
  end
end
