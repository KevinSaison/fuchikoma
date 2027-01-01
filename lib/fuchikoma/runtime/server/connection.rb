# frozen_string_literal: true

require "socket"

module Fuchikoma
  module Runtime
    class Server
      # One accepted connection, as the block of a Server receives it.
      class Connection
        attr_reader :socket

        def initialize(socket)
          @socket = socket
          @idle = @draining = false
          @on_drain = nil
        end

        # Runs the block in a task of its own, a supervised child of the calling
        # one, and returns that Task once it has finished. An error in the block
        # is reported and does not reach the caller, unless it asks with
        # Task#wait, which also gives the value of the block.
        def request(&)
          Runtime.current_task.spawn(name: "request", supervised: true, &).join
        end

        # Runs a block that waits for the client to start something new, and
        # returns its value. While the block runs, a shutdown ends the reading
        # side of the socket: what was already received can be read, then the
        # end of the stream.
        def idle
          @idle = true
          end_reading if @draining
          yield
        ensure
          @idle = false
        end

        # The Addrinfo of the client, and the one it connected to.
        def remote_address
          @remote_address ||= @socket.remote_address
        end

        def local_address
          @local_address ||= @socket.local_address
        end

        # Whether the server asked the connection to end. It should then finish
        # what it is doing and take nothing new.
        def draining?
          @draining
        end

        # Calls the block when the server asks the connection to end, or now if
        # it has. It is for a protocol that has its own way to say so, and must
        # not wait.
        def on_drain(&hook)
          @draining ? hook.call : @on_drain = hook
        end

        # Asks the connection to end. Server#drain calls this.
        #
        # @api private
        def drain
          @draining = true
          end_reading if @idle
          @on_drain&.call
        end

        private

        def end_reading
          @socket.shutdown(Socket::SHUT_RD)
        rescue IOError, SystemCallError
          # Already closed or reset: there is nothing left to end.
        end
      end
    end
  end
end
