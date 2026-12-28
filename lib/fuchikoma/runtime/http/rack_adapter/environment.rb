# frozen_string_literal: true

require "stringio"

module Fuchikoma
  module Runtime
    module HTTP
      class RackAdapter
        # The Rack environment of a Request.
        module Environment
          # Header fields that do not become an HTTP_ variable. The first two
          # have a variable of their own. The body is already decoded. An
          # application that calls another server would take HTTP_PROXY, made
          # from a Proxy header, for the proxy to use.
          SPECIAL = %w[content-type content-length transfer-encoding proxy].freeze
          HOST = /\A(\[[^\]]*\]|[^:]*)(?::(\d*))?\z/
          private_constant :SPECIAL, :HOST

          class << self
            def build(request)
              env = variables(request)
              add_server(env, request)
              add_content(env, request)
              add_headers(env, request.headers)
              env
            end

            private

            def variables(request)
              {
                "REQUEST_METHOD" => request.request_method.dup, "SCRIPT_NAME" => "",
                "PATH_INFO" => request.path.dup, "QUERY_STRING" => request.query.dup,
                "SERVER_PROTOCOL" => "HTTP/#{request.version}",
                "REMOTE_ADDR" => ip_of(request.remote_address),
                "rack.url_scheme" => "http", "rack.errors" => $stderr,
                "rack.input" => StringIO.new(request.body)
              }.compact
            end

            # From the Host header, or else from the address that was connected
            # to, as an HTTP/1.0 request may come without one.
            def add_server(env, request)
              name, port = named(request.headers["host"])
              name, port = connected(request.local_address) if name.empty?
              env["SERVER_NAME"] = name
              env["SERVER_PORT"] = port unless port.empty?
            end

            def named(host)
              match = HOST.match(host.to_s)
              match ? [match[1].to_s, match[2].to_s] : ["", ""]
            end

            def connected(address)
              return ["localhost", ""] unless address&.ip?

              name = address.ip_address
              [name.include?(":") ? "[#{name}]" : name, address.ip_port.to_s]
            end

            def add_content(env, request)
              type = request.headers["content-type"]
              env["CONTENT_TYPE"] = type.dup if type
              return unless request.headers.key?("content-length") || request.headers.key?("transfer-encoding")

              env["CONTENT_LENGTH"] = request.body.bytesize.to_s
            end

            # A name with an underscore is dropped: it would be taken for the
            # name with a hyphen, which a proxy in front may have checked or set.
            def add_headers(env, headers)
              headers.each do |name, value|
                next if SPECIAL.include?(name) || name.include?("_")

                env["HTTP_#{name.upcase.tr("-", "_")}"] = value.dup
              end
            end

            def ip_of(address)
              address.ip_address if address&.ip?
            end
          end
        end
      end
    end
  end
end
