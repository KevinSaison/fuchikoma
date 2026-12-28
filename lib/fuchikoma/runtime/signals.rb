# frozen_string_literal: true

module Fuchikoma
  module Runtime
    # Turns SIGINT and SIGTERM into a graceful shutdown of the loop.
    #
    # Only the first signal is taken: its handler puts back the handlers that
    # were there before, so that a second one does what it would have done
    # without Fuchikoma, even when the loop is blocked and cannot shut down.
    class Signals
      NAMES = %w[INT TERM].freeze

      def initialize
        # A signal handler may not take a lock, but it may write to a pipe.
        @reader, @writer = IO.pipe
        @previous = {}
      end

      def install
        NAMES.each do |name|
          @previous[name] = Signal.trap(name) do
            restore
            @writer.write_nonblock(".", exception: false)
          end
        end
      end

      # Waits, in a fiber of its own, for a signal or for the root task to end.
      def watch(root, shutdown)
        in_fiber do
          shutdown.request if @reader.read(1)
        end
        in_fiber do
          root.join
          close
        end
      end

      # Puts the handlers back and ends the wait of #watch. Safe to call twice.
      def close
        restore
        @writer.close
      end

      # Releases the pipe. Only once the fibers of #watch have ended: closing it
      # under a fiber that waits raises, and would hide what stopped the loop.
      def release
        close
        @reader.close
      end

      private

      def restore
        previous = @previous
        @previous = {}
        previous.each { |name, handler| Signal.trap(name, handler || "DEFAULT") }
      end

      def in_fiber
        Fiber.schedule do
          Fiber[Scheduler::TAG] = nil
          yield
        end
      end
    end
  end
end
