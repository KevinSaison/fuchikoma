# frozen_string_literal: true

module Fuchikoma
  module Runtime
    module Scheduler
      class Deterministic < IOEvent
        # The pure Ruby selector of io-event, with a ready list of its own that
        # is run in an order drawn from the seed. The same selector on every
        # platform, so that a seed means the same everywhere.
        class Selector < ::IO::Event::Selector::Select
          # Tells the selector below that there is work, so that it does not
          # sleep over a push made by another thread.
          module Mark
            def self.alive?
              true
            end

            def self.transfer; end
          end

          # A fiber that stepped aside and wants to go on, unless it has
          # meanwhile been resumed by something else.
          class Aside
            def initialize(fiber)
              @fiber = fiber
            end

            def alive?
              @fiber&.alive?
            end

            def transfer
              @fiber&.transfer
            end

            def cancel
              @fiber = nil
            end
          end

          def initialize(loop, random)
            @random = random
            @pending = Thread::Queue.new
            @awaiting_io = 0
            @batch = [] # : Array[untyped]
            super(loop)
            # The selector's own wait for wake-ups, started just above, is not
            # one that keeps time from moving.
            @awaiting_io = 0
          end

          def push(fiber)
            @pending.push(fiber)
            super(Mark)
          end

          def ready?
            !@batch.empty? || !@pending.empty?
          end

          def awaiting_io?
            @awaiting_io.positive?
          end

          def io_wait(fiber, io, events)
            @awaiting_io += 1
            super
          ensure
            @awaiting_io -= 1
          end

          # +Fiber.schedule+: the new fiber runs now, the caller later.
          def resume(fiber, *)
            aside = Aside.new(Fiber.current)
            push(aside)
            fiber.transfer(*)
          ensure
            aside&.cancel
          end

          def yield
            aside = Aside.new(Fiber.current)
            push(aside)
            self.loop.transfer
          ensure
            aside&.cancel
          end

          # Runs what was ready when called, then polls the IO.
          def select(duration = nil)
            run_ready
            super(ready? ? 0 : duration)
          end

          private

          # One at a time, so that an error that comes out of one leaves the
          # others ready.
          def run_ready
            @batch.concat(Array.new(@pending.size) { @pending.pop }.shuffle!(random: @random))
            while (fiber = @batch.shift)
              fiber.transfer if fiber.alive?
            end
          end
        end
      end
    end
  end
end
