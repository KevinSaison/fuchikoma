# frozen_string_literal: true

module Fuchikoma
  module Runtime
    module Scheduler
      class IOEvent
        # The hooks that start fibers, make them wait and wake them.
        module Waiting
          # Set on a fiber each time a wait of it is cut short from outside, so
          # that the wake-ups meant for that wait can be told apart and dropped.
          INTERRUPTS = :@fuchikoma_interrupts

          def self.interrupted(fiber)
            fiber.instance_variable_set(INTERRUPTS, interrupts(fiber) + 1)
          end

          def self.interrupts(fiber)
            fiber.instance_variable_get(INTERRUPTS) || 0
          end

          # Wakes a fiber from the ready list, unless the wait it was meant for
          # was interrupted meanwhile. Waking it then would end a later wait,
          # such as a +sleep+, too early.
          class PendingWake
            def initialize(fiber)
              @fiber = fiber
              @interrupts = Waiting.interrupts(fiber)
            end

            def alive?
              @fiber.alive?
            end

            def transfer
              @fiber.transfer if Waiting.interrupts(@fiber) == @interrupts
            end
          end

          # Raises an exception in a fiber from the ready list.
          class PendingRaise
            def initialize(fiber, exception)
              @fiber = fiber
              @exception = exception
            end

            def alive?
              @fiber.alive?
            end

            def transfer
              Waiting.interrupted(@fiber)
              @fiber.raise(@exception)
            end
          end

          # The interrupts asked for by tag, delivered together from the ready
          # list: one pass over the waiting fibers serves all of them, so that
          # cancelling many tasks at once stays linear.
          class PendingTagged
            def initialize(waiting)
              @waiting = waiting
              @exceptions = {}
            end

            # True when this is the first one, and the object must be queued.
            def add?(tag, exception)
              first = @exceptions.empty?
              @exceptions[tag] = exception
              first
            end

            def alive?
              true
            end

            def transfer
              exceptions = @exceptions
              @exceptions = {}
              targets = @waiting.select { |_fiber, tag| exceptions.key?(tag) }.to_a
              targets.each { |fiber, tag| interrupt(fiber, exceptions.fetch(tag)) }
            end

            private

            # Not a fiber that stopped waiting while an earlier one was running.
            def interrupt(fiber, exception)
              return unless fiber.alive? && @waiting.key?(fiber)

              Waiting.interrupted(fiber)
              fiber.raise(exception)
            end
          end

          # +Fiber.schedule+: starts the block at once, until its first wait.
          def fiber(*, &)
            fiber = Fiber.new(&)
            suspend { @selector.resume(fiber, *) }
            fiber
          end

          def kernel_sleep(duration = nil)
            block(:sleep, duration)
          end

          # Returns false when the time ran out, true when woken.
          def block(_blocker, timeout = nil)
            fiber = Fiber.current
            timer = timeout && @timers.after(timeout) { time_out(fiber) }
            suspend { @selector.transfer != false }
          ensure
            timer&.cancel!
          end

          # May be called from another thread.
          def unblock(_blocker, fiber)
            ready(PendingWake.new(fiber))
          end

          def yield
            suspend { @selector.yield }
          end

          def fiber_interrupt(fiber, exception)
            ready(PendingRaise.new(fiber, exception))
          end

          def timeout_after(duration, exception_class, message)
            fiber = Fiber.current
            timer = @timers.after(duration) { expire(fiber, exception_class, message) }
            yield duration
          ensure
            timer&.cancel!
          end

          private

          # Puts an object that answers to +alive?+ and +transfer+ on the ready
          # list of the loop.
          def ready(pending)
            selector = @selector
            return unless selector

            selector.push(pending)
            selector.wakeup
          end

          # The time of a #block ran out.
          def time_out(fiber)
            return unless fiber.alive?

            Waiting.interrupted(fiber)
            fiber.transfer(false)
          end

          # The time of a #timeout_after ran out.
          def expire(fiber, exception_class, message)
            return unless fiber.alive?

            Waiting.interrupted(fiber)
            fiber.raise(exception_class, message)
          end
        end
      end
    end
  end
end
