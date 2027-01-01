# frozen_string_literal: true

require_relative "delivery"
require_relative "keep_alive"

module Fuchikoma
  module Runtime
    module HTTP
      # Serves the HTTP/1.1 requests of a connection of a Server, one after the
      # other, in the order they arrive. The block receives the Request and
      # returns a status, a Hash of headers and a body that answers to +each+.
      # It runs in the task of the request.
      #
      # The connection stays open for the next request unless the client asks to
      # close, speaks HTTP/1.0, has sent +max_requests+, or the block answers
      # with a "connection: close" header. It is closed without a word when no
      # request starts within +idle_timeout+.
      #
      # A request that cannot be served is answered with its status and no
      # body, without calling the block, and closes the connection. An error in
      # the block is reported by the runtime and answered with 500.
      #
      # @example
      #   require "fuchikoma"
      #   require "socket"
      #
      #   listener = TCPServer.new("127.0.0.1", 0)
      #   hello = Fuchikoma::Runtime::HTTP::Handler.new do |request|
      #     [200, { "content-type" => "text/plain" }, ["Hello from #{request.path}"]]
      #   end
      #   server = Fuchikoma::Runtime::Server.new(listener, &hello)
      #
      #   Fuchikoma::Runtime.run do
      #     server.start
      #     client = TCPSocket.new("127.0.0.1", listener.addr[1])
      #     client.write("GET /you HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n")
      #     client.read.end_with?("Hello from /you") # => true
      #     client.close
      #     server.stop
      #   end
      #   listener.close
      class Handler
        include Delivery

        def initialize(limits = Limits.new, &app)
          raise ArgumentError, "an HTTP handler needs a block that answers a request" unless app

          @limits = limits
          @app = app
        end

        # Serves the connection, as the block of a Server.
        def call(connection)
          reader = Reader.new(connection.socket)
          # Nothing came in time: there is no connection to speak of.
          return if @limits.http2 && !started?(connection, reader)
          return multiplex(connection, reader) if multiplexed?(reader)

          served = 0
          # One call each, so that nothing of a request is held while the
          # connection waits for the next.
          served += 1 while exchange(connection, reader, served + 1)
        rescue ParseError => e
          deliver(connection.socket, Response.serialize(e.status, {}, []), false)
        rescue IOError, SystemCallError
          # The client went away. That is not a failure of the server.
        end

        def to_proc
          ->(connection) { call(connection) }
        end

        private

        # Whether the client opens with the HTTP/2 preface, as one that knows
        # the server speaks it does. There is no upgrade from HTTP/1.1.
        def multiplexed?(reader)
          return false unless @limits.http2

          within(@limits.header_timeout) { reader.opens_with?(H2::PREFACE) }
        rescue Expired
          raise ParseError, 408
        end

        def multiplex(connection, reader)
          H2::Session.new(connection, @limits, @app).run(reader.rest)
        end

        # Serves the next request. True when another one may follow.
        def exchange(connection, reader, number)
          request = receive(connection, reader)
          return false unless request

          respond(connection, request, KeepAlive.request?(request, number, @limits))
        end

        # The request, or nil when none was started in time.
        def receive(connection, reader)
          return unless started?(connection, reader)

          request = within(@limits.header_timeout) { Parser.head(reader, @limits) }
          framing = Body.framing(request, @limits)
          welcome(connection.socket, request, framing)
          complete(connection, request, within(@limits.body_timeout) { Body.read(reader, framing, @limits) })
        rescue Expired
          raise ParseError, 408
        end

        def complete(connection, request, body)
          request.with(body: body.freeze, headers: request.headers.freeze,
                       remote_address: connection.remote_address, local_address: connection.local_address)
        end

        def started?(connection, reader)
          within(@limits.idle_timeout) { connection.idle { reader.next_message } }
          true
        rescue Expired
          false
        end

        # Answers Expect before the body is read.
        def welcome(socket, request, framing)
          expectation = request.headers["expect"]
          return unless expectation && request.version == "1.1"
          raise ParseError, 417 unless expectation.casecmp?("100-continue")

          within(@limits.write_timeout) { socket.write("HTTP/1.1 100 Continue\r\n\r\n") } if framing
        end

        def respond(connection, request, keep)
          head = request.request_method == "HEAD"
          task = connection.request { answer(connection, request, head, keep) }
          bytes, keep = answer_of(connection, task, head, keep)
          deliver(connection.socket, bytes, keep)
        end

        # The bytes of the response, and whether the connection stays open.
        def answer(connection, request, head, keep)
          status, headers, body = @app.call(request)
          keep &&= !connection.draining? && KeepAlive.response?(headers)
          [Response.serialize(status, headers, body, head: head, close: !keep), keep]
        end

        def answer_of(connection, task, head, keep)
          task.wait
        rescue StandardError, ScriptError, SystemStackError
          keep &&= !connection.draining?
          [Response.serialize(500, {}, [], head: head, close: !keep), keep]
        end
      end
    end
  end
end
