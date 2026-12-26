# frozen_string_literal: true

require "English"
require "io/event"

require_relative "io_event/waiting"
require_relative "io_event/input_output"
require_relative "io_event/off_loop"
require_relative "io_event/blocking_operations"

module Fuchikoma
  module Runtime
    module Scheduler
      # The default adapter, built on the selectors and timers of +io-event+.
      #
      # Create it, run it and close it on the same fiber, normally the main fiber
      # of the loop thread. An exception that no fiber rescues comes out of #run.
      # Time limits are cooperative: they act only when the fiber waits.
      #
      # It keeps a reference to every fiber that waits: Ruby keeps none that the
      # garbage collector sees to a fiber that waits for a Queue, a Mutex or a
      # thread, and resuming a collected fiber crashes the process.
      #
      # @example
      #   require "fuchikoma"
      #
      #   scheduler = Fuchikoma::Runtime::Scheduler::IOEvent.new
      #   Fiber.set_scheduler(scheduler)
      #   Fiber.schedule { sleep(0.1) }
      #   scheduler.run
      #   Fiber.set_scheduler(nil)
      class IOEvent
        include Waiting
        include InputOutput
        include OffLoop

        # +selector+ is an io-event selector whose loop is the current fiber.
        # The default is the best one io-event has for this platform.
        def initialize(selector: ::IO::Event::Selector.new(Fiber.current))
          @loop = Fiber.current
          @selector = selector
          @timers = ::IO::Event::Timers.new
          # The fibers that wait for the loop to resume them, each with the tag
          # it waits under. Holding them here keeps them alive.
          @waiting = {}
          @waiting.compare_by_identity
          @interrupts = PendingTagged.new(@waiting)
          add_optional_hooks
        end

        # Runs the event loop until no scheduled fiber is waiting.
        def run
          check_loop_fiber
          raise Error, "the scheduler is closed" if closed?

          run_once until @waiting.empty?
        end

        # Raises +exception+ in the fibers that wait under +tag+. It happens from
        # the loop, so that each of them is at a wait when it does.
        def interrupt_tagged(tag, exception)
          ready(@interrupts) if @interrupts.add?(tag, exception)
        end

        # Releases the selector. Safe to call twice.
        def close
          return if closed?

          check_loop_fiber
          @workers&.close
          selector = @selector
          @selector = nil
          selector.close
        end

        # Whether #close was called.
        def closed?
          @selector.nil?
        end

        # Called by Ruby when the scheduler is replaced or its thread ends: the
        # waiting fibers run to completion first, unless an exception is being
        # raised.
        def scheduler_close
          run unless $ERROR_INFO || closed?
        ensure
          close
        end

        private

        def check_loop_fiber
          return if Fiber.current.equal?(@loop)

          raise Error, "call this on the fiber that created the scheduler, not from a scheduled fiber"
        end

        def run_once
          interval = @timers.wait_interval
          @selector.select(interval&.negative? ? 0 : interval)
          @timers.fire
        end

        def suspend
          fiber = Fiber.current
          @waiting[fiber] = Fiber[TAG]
          yield
        ensure
          @waiting.delete(fiber)
        end

        # Hooks that exist only when the selector can back them. Ruby does the
        # work itself when a hook is missing.
        def add_optional_hooks
          extend(BufferedIO) if @selector.respond_to?(:io_read)
          extend(PositionalIO) if @selector.respond_to?(:io_pread)
          extend(ClosingIO) if @selector.respond_to?(:io_close)
          add_blocking_operations if defined?(::IO::Event::WorkerPool)
        end

        def add_blocking_operations
          @workers = ::IO::Event::WorkerPool.new
          extend(BlockingOperations)
        end
      end
    end
  end
end
