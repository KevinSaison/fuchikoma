# frozen_string_literal: true

module Fuchikoma
  module Runtime
    module Scheduler
      class IOEvent
        # The hook that every selector backs for input and output, and the
        # optional ones.
        module InputOutput
          # Returns the ready events, or false when +timeout+ ran out. Without a
          # +timeout+, the +timeout+ of the IO raises IO::TimeoutError.
          def io_wait(io, events, timeout = nil)
            return limit_io(io) { wait_for(io, events) } unless timeout

            fiber = Fiber.current
            expired = false
            timer = @timers.after(timeout) do
              expired = true
              fiber.transfer
            end
            wait_for(io, events) { expired }
          ensure
            timer&.cancel!
          end

          private

          def wait_for(io, events)
            suspend do
              loop do
                ready = @selector.io_wait(Fiber.current, io, events)
                break ready if ready
                break false if block_given? && yield
              end
            end
          end

          def limit_io(io)
            fiber = Fiber.current
            seconds = io.timeout
            timer = seconds && @timers.after(seconds) do
              fiber.raise(::IO::TimeoutError, "no IO progress within #{seconds} s")
            end
            yield
          ensure
            timer&.cancel!
          end
        end

        # Reads and writes done by the selector.
        module BufferedIO
          def io_read(io, buffer, length, offset)
            limit_io(io) { suspend { @selector.io_read(Fiber.current, io, buffer, length, offset) } }
          end

          def io_write(io, buffer, length, offset)
            limit_io(io) { suspend { @selector.io_write(Fiber.current, io, buffer, length, offset) } }
          end
        end

        # Reads and writes at a position, which only some selectors have.
        module PositionalIO
          def io_pread(io, buffer, from, length, offset)
            suspend { @selector.io_pread(Fiber.current, io, buffer, from, length, offset) }
          end

          def io_pwrite(io, buffer, from, length, offset)
            suspend { @selector.io_pwrite(Fiber.current, io, buffer, from, length, offset) }
          end
        end

        # Closing a file descriptor through the selector, on Ruby 4.0 and later.
        module ClosingIO
          def io_close(descriptor)
            @selector.io_close(descriptor)
          end
        end
      end
    end
  end
end
