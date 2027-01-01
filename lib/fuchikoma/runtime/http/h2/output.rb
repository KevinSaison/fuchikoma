# frozen_string_literal: true

require "socket"

module Fuchikoma
  module Runtime
    module HTTP
      module H2
        # What a connection has to send. Any fiber adds to it, and one task
        # writes, so that the bytes of two frames are never mixed. It is also
        # where fibers wait for room to send.
        class Output
          include Delivery

          # Above this many bytes not yet written, nothing more is taken in.
          HIGH = 64 * 1024
          # The ioctl of Linux that counts the bytes sent and not acknowledged.
          SIOCOUTQ = 0x5411
          private_constant :HIGH, :SIOCOUTQ

          def initialize(socket, limits)
            @socket = socket
            @limits = limits
            @bytes = String.new(encoding: Encoding::BINARY)
            @lock = Thread::Mutex.new
            @added = Thread::ConditionVariable.new
            @progress = Thread::ConditionVariable.new
            @closed = @broken = @finishing = @shut = @heard = false
          end

          def <<(bytes)
            return self if @broken || @shut

            @bytes << bytes
            @lock.synchronize { @added.signal }
            self
          end

          # Nothing will follow: #run half-closes the socket once all is written.
          def finish
            @finishing = true
            @lock.synchronize { @added.signal }
          end

          # The client has sent something.
          def heard
            @heard = true
          end

          def full?
            !@broken && @bytes.bytesize >= HIGH
          end

          # Waits until something was written, or the peer gave more room.
          def wait
            @lock.synchronize { @progress.wait(@lock) }
          end

          def progress
            @lock.synchronize { @progress.broadcast }
          end

          # No more will be added: #run returns once all is written.
          def close
            @closed = true
            @lock.synchronize { @added.signal }
          end

          # Writes until closed or finished, or until the client stops taking it.
          def run
            while (bytes = take)
              within(@limits.write_timeout) { @socket.write(bytes) }
              progress
            end
            half_close unless @closed
          rescue Expired, IOError, SystemCallError
            give_up
          end

          private

          def take
            @lock.synchronize { @added.wait(@lock) while @bytes.empty? && !@closed && !@finishing }
            return if @bytes.empty?

            bytes = @bytes
            @bytes = String.new(encoding: Encoding::BINARY)
            bytes
          end

          # Tells the client that all was sent, and leaves it time to close. Its
          # end is what wakes the fiber that reads.
          def half_close
            @shut = true
            @socket.shutdown(Socket::SHUT_WR)
            @socket.shutdown(Socket::SHUT_RD) unless closed_in_time?
          end

          # Whether #close was called in time. The client is given +write_timeout+
          # at most. It is no longer waited for once it has been silent for LINGER
          # and has acknowledged all that was sent: closing earlier, its next
          # frame would reset the connection and what it has not received be lost.
          def closed_in_time?
            left = @limits.write_timeout
            while left.positive? && !@closed
              wait = [LINGER, left].min
              @heard = false
              @lock.synchronize { @added.wait(@lock, wait) unless @closed }
              break unless @heard || unacknowledged?

              left -= wait
            end
            @closed
          end

          # True when this cannot be told, which is the case outside Linux.
          def unacknowledged?
            return true unless RUBY_PLATFORM.include?("linux")

            count = [0].pack("i")
            @socket.ioctl(SIOCOUTQ, count)
            count.unpack1("i").to_i.positive?
          rescue NoMethodError, SystemCallError
            true
          end

          # Ends the connection, which wakes the fiber that reads it.
          def give_up
            @broken = true
            @bytes.clear
            progress
            begin
              @socket.shutdown(Socket::SHUT_RDWR)
            rescue IOError, SystemCallError
              # Already closed or reset.
            end
          end
        end
      end
    end
  end
end
