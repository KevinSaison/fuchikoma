# frozen_string_literal: true

require "socket"
require "timeout"

module Fuchikoma
  module Runtime
    module HTTP
      # Serves one HTTP/1.1 request on a connection of a Server, then closes it.
      # The block receives the Request and returns a status, a Hash of headers
      # and a body that answers to +each+. It runs in the task of the request.
      #
      # A request that cannot be served is answered with its status and no
      # body, without calling the block. An error in the block is reported by
      # the runtime and answered with 500.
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
      #     client.write("GET /you HTTP/1.1\r\nHost: localhost\r\n\r\n")
      #     client.read.end_with?("Hello from /you") # => true
      #     client.close
      #     server.stop
      #   end
      #   listener.close
      class Handler
        # A time limit of this handler, which nothing else raises.
        class Expired < StandardError
        end
        # Seconds left to a client to close after its response.
        LINGER = 1.0
        private_constant :Expired, :LINGER

        def initialize(limits = Limits.new, &app)
          raise ArgumentError, "an HTTP handler needs a block that answers a request" unless app

          @limits = limits
          @app = app
        end

        # Serves the connection, as the block of a Server.
        def call(connection)
          request = receive(connection.socket)
          respond(connection, request) if request
        rescue ParseError => e
          deliver(connection.socket, Response.serialize(e.status, {}, []))
        rescue IOError, SystemCallError
          # The client went away. That is not a failure of the server.
        end

        def to_proc
          ->(connection) { call(connection) }
        end

        private

        # The request, or nil when the client sent nothing in time.
        def receive(socket)
          reader = Reader.new(socket)
          return unless started?(reader)

          request = within(@limits.header_timeout) { Parser.head(reader, @limits) }
          framing = Body.framing(request, @limits)
          welcome(socket, request, framing)
          request.with(body: within(@limits.body_timeout) { Body.read(reader, framing, @limits) }.freeze,
                       headers: request.headers.freeze)
        rescue Expired
          raise ParseError, 408
        end

        def started?(reader)
          within(@limits.idle_timeout) { reader.wait }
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

        def respond(connection, request)
          head = request.request_method == "HEAD"
          task = connection.request { answer(request, head) }
          deliver(connection.socket, answer_of(task, head))
        end

        def answer(request, head)
          status, headers, body = @app.call(request)
          Response.serialize(status, headers, body, head: head)
        end

        def answer_of(task, head)
          task.wait
        rescue StandardError, ScriptError, SystemStackError
          Response.serialize(500, {}, [], head: head)
        end

        def deliver(socket, bytes)
          within(@limits.write_timeout) { socket.write(bytes) }
          linger(socket)
        rescue Expired, IOError, SystemCallError
          # The client does not take its response: the connection is dropped.
        end

        # Closing with bytes left unread would reset the connection, and the
        # client could lose the response. So what it still sends is read away,
        # up to a point.
        def linger(socket)
          socket.close_write
          left = @limits.max_body
          within(LINGER) do
            while left.positive?
              left -= socket.readpartial(16 * 1024).bytesize
              sleep(0)
            end
          end
        end

        def within(seconds, &)
          # Untyped: the signature of Timeout does not forward a block.
          (_ = Timeout).timeout(seconds, Expired, &)
        end
      end
    end
  end
end
