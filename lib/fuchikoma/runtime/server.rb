# frozen_string_literal: true

require_relative "server/connection"

module Fuchikoma
  module Runtime
    # Accepts the connections of a listening socket and serves each one in its
    # own task. It reads and writes nothing itself: the block it is given does.
    #
    # A connection is supervised: its error is reported and stops nothing else.
    # Its socket is closed when the block ends. With +max_connections+ open, the
    # server stops accepting until one closes; new ones wait in the backlog of
    # the listening socket.
    #
    # The listening socket belongs to the caller, who closes it. A shutdown of
    # the loop calls #drain, which closes it too.
    #
    # @example
    #   require "fuchikoma"
    #   require "socket"
    #
    #   listener = TCPServer.new("127.0.0.1", 0)
    #   server = Fuchikoma::Runtime::Server.new(listener) do |connection|
    #     while (line = connection.socket.gets)
    #       connection.request { connection.socket.write(line) }
    #     end
    #   end
    #
    #   Fuchikoma::Runtime.run do
    #     server.start
    #     client = TCPSocket.new("127.0.0.1", listener.addr[1])
    #     client.puts("hello")
    #     client.gets # => "hello\n"
    #     client.close
    #     server.stop
    #   end
    #   listener.close
    class Server
      # Errors of a connection that was lost before it was accepted.
      LOST = [Errno::ECONNABORTED, Errno::EPROTO].freeze
      # The process or the system is out of what a connection needs. Accepting
      # again at once would only spin.
      EXHAUSTED = [Errno::EMFILE, Errno::ENFILE, Errno::ENOBUFS, Errno::ENOMEM].freeze
      # The listening socket was closed or shut down.
      CLOSED = [IOError, Errno::EBADF, Errno::EINVAL].freeze
      # Seconds to wait before accepting again after an EXHAUSTED error.
      PAUSE = 0.1
      private_constant :LOST, :EXHAUSTED, :CLOSED, :PAUSE

      def initialize(listener, max_connections: Config.new.max_connections, &handler)
        raise ArgumentError, "a server needs a block that serves a connection" unless handler

        @listener = listener
        @handler = handler
        # One entry for each open connection.
        @slots = Thread::SizedQueue.new(max_connections)
        @task = @acceptor = nil
        @stopping = @draining = @exhausted = false
        @connections = {}
        @connections.compare_by_identity
      end

      # Starts accepting, in a child of the current task, and returns the server.
      def start
        raise Error, "the server was already started" if @task

        @task = Runtime.spawn(name: "server") { open_up }
        Runtime.on_shutdown { drain }
        self
      end

      # Stops accepting. Open connections go on until their block ends.
      def stop
        @stopping = true
        @acceptor&.cancel
      end

      # Stops accepting, closes the listening socket so that new connections are
      # refused, and asks the open connections to end. An idle one ends at once,
      # a busy one after its response.
      def drain
        @draining = true
        stop
        # Else the acceptor closes it, when it no longer waits on it.
        @listener.close if @acceptor&.finished?
        @connections.each_key(&:drain)
      end

      # Waits until the server has stopped and every connection has ended.
      def wait
        task = @task
        raise Error, "the server was not started" unless task

        task.wait
      end

      private

      # The connections are children of the server task, not of the one that
      # accepts, so that stopping to accept leaves them open.
      def open_up
        server = Runtime.current_task
        server.spawn(name: "accept") { accept_connections(server) }
      end

      def accept_connections(server)
        # Not from the value of +spawn+, which comes back too late: #stop may be
        # called before the server task goes on.
        @acceptor = Runtime.current_task
        until @stopping
          @slots.push(true)
          socket = accept
          break @slots.pop unless socket

          serve(server, socket)
        end
      ensure
        @listener.close if @draining
      end

      # The next connection, or nil once the listening socket is closed.
      def accept
        @listener.accept.tap { @exhausted = false }
      rescue *LOST
        retry
      rescue *EXHAUSTED => e
        pause(e)
        retry
      rescue *CLOSED
        raise unless @listener.closed? || @stopping

        nil
      end

      # Reports the first error of a series only.
      def pause(error)
        Runtime.current_task.report(error) unless @exhausted
        @exhausted = true
        sleep(PAUSE)
      end

      def serve(server, socket)
        server.spawn(name: "connection", supervised: true) do
          handle(Connection.new(socket))
        ensure
          release(socket)
        end
      end

      def handle(connection)
        @connections[connection] = true
        connection.drain if @draining
        @handler.call(connection)
      ensure
        @connections.delete(connection)
      end

      def release(socket)
        socket.close
      ensure
        @slots.pop
      end
    end
  end
end
