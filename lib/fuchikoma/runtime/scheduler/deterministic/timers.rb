# frozen_string_literal: true

module Fuchikoma
  module Runtime
    module Scheduler
      class Deterministic < IOEvent
        # The timers of io-event, on a virtual clock. A timer that is due joins
        # the ready list, so that the seed also orders what is due together.
        class Timers < ::IO::Event::Timers
          # The call of a timer that is due, unless it was cancelled since.
          class Due
            def initialize(handle, block)
              @handle = handle
              @block = block
            end

            def alive?
              true
            end

            def transfer
              @block.call unless @handle.cancelled?
            end
          end

          attr_reader :now

          def initialize(selector)
            super()
            @selector = selector
            @now = 0.0
          end

          def after(offset, &expired)
            handle = nil
            # Steep 2.2 crashes on a +super+ without arguments that has a block.
            handle = super(offset) { @selector.push(Due.new(handle, expired)) } # rubocop:disable Style/SuperArguments
          end

          # Moves the clock forward, always by something.
          def advance(interval)
            @now = [@now + interval, @now.next_float].max
          end
        end
      end
    end
  end
end
