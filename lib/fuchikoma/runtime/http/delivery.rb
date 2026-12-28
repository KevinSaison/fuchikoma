# frozen_string_literal: true

require "socket"
require "timeout"

module Fuchikoma
  module Runtime
    module HTTP
      # How a Handler puts a response on the wire, and closes after the last.
      module Delivery
        # Seconds left to a client to close after the last response.
        LINGER = 1.0
        private_constant :LINGER

        # A time limit of the handler, which nothing else raises.
        class Expired < StandardError
        end
        private_constant :Expired

        private

        # True when the client took the response and the connection stays open.
        def deliver(socket, bytes, keep)
          within(@limits.write_timeout) { socket.write(bytes) }
          return true if keep

          linger(socket)
          false
        rescue Expired, IOError, SystemCallError
          # The client does not take its response: the connection is dropped.
          false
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
