# frozen_string_literal: true

require_relative "rack_adapter/environment"
require_relative "rack_adapter/stream"

module Fuchikoma
  module Runtime
    module HTTP
      # Runs a Rack 3 application behind a Handler. It does not load the +rack+
      # gem: the specification is a contract of plain objects. ADR 005 gives
      # the choices made here.
      #
      # The application runs in the task of the request. Its whole body is read,
      # and closed, before the response is written, so a body that never ends
      # is never sent. There is no hijacking.
      #
      # @example
      #   require "fuchikoma"
      #   require "socket"
      #
      #   listener = TCPServer.new("127.0.0.1", 0)
      #   app = ->(env) { [200, { "content-type" => "text/plain" }, ["Hello #{env["PATH_INFO"]}"]] }
      #   adapter = Fuchikoma::Runtime::HTTP::RackAdapter.new(app)
      #   server = Fuchikoma::Runtime::Server.new(listener, &Fuchikoma::Runtime::HTTP::Handler.new(&adapter))
      #
      #   Fuchikoma::Runtime.run do
      #     server.start
      #     client = TCPSocket.new("127.0.0.1", listener.addr[1])
      #     client.write("GET /you HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n")
      #     client.read.end_with?("Hello /you") # => true
      #     client.close
      #     server.stop
      #   end
      #   listener.close
      class RackAdapter
        def initialize(app)
          raise ArgumentError, "a Rack application answers to call" unless app.respond_to?(:call)

          @app = app
        end

        # Answers a Request, as the block of a Handler.
        def call(request)
          env = Environment.build(request)
          status, headers, body = @app.call(env)
          content = read(body, env["rack.input"])
          [status, sendable(headers), [content]]
        end

        def to_proc
          ->(request) { call(request) }
        end

        private

        # The bytes of a body, which is closed however reading it ends.
        def read(body, input)
          return stream(body, input) unless body.respond_to?(:each)

          content = String.new(encoding: Encoding::BINARY)
          body.each { |part| content << part.b }
          content
        ensure
          body.close if body.respond_to?(:close)
        end

        # A streaming body: what it writes is kept until it returns.
        def stream(body, input)
          stream = Stream.new(input)
          body.call(stream)
          stream.written
        ensure
          stream&.close
        end

        # Without the headers that are words to the server, which a client must
        # not receive.
        def sendable(headers)
          headers.reject { |name, _| name.to_s.start_with?("rack.") }
        end
      end
    end
  end
end
