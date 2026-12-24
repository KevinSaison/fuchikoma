# frozen_string_literal: true

module Fuchikoma
  module Runtime
    module Scheduler
      class IOEvent
        # The hooks that start fibers, make them wait and wake them.
        module Waiting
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
              @fiber.raise(@exception)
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
            timer = timeout && @timers.after(timeout) { fiber.transfer(false) if fiber.alive? }
            suspend { @selector.transfer != false }
          ensure
            timer&.cancel!
          end

          # May be called from another thread.
          def unblock(_blocker, fiber)
            selector = @selector
            return unless selector

            selector.push(fiber)
            selector.wakeup
          end

          def yield
            suspend { @selector.yield }
          end

          def fiber_interrupt(fiber, exception)
            unblock(:interrupt, PendingRaise.new(fiber, exception))
          end

          def timeout_after(duration, exception_class, message)
            fiber = Fiber.current
            timer = @timers.after(duration) { fiber.raise(exception_class, message) if fiber.alive? }
            yield duration
          ensure
            timer&.cancel!
          end
        end
      end
    end
  end
end
