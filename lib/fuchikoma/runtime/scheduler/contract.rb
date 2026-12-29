# frozen_string_literal: true

require "socket"
require "timeout"
require "fuchikoma"

require_relative "contract/waits"
require_relative "contract/behaviour"
require_relative "contract/limits"
require_relative "contract/interrupts"

module Fuchikoma
  module Runtime
    module Scheduler
      # The contract of a scheduler adapter, as Minitest tests. It has one test
      # for each row of the "what yields" table of RFC 001, and tests of the
      # adapter's own behaviour. Include it in a test class that says how to
      # build the adapter. Minitest is not loaded here: your test suite does it.
      #
      # An adapter that blocks where it should yield makes a test fail. One that
      # loses a wakeup makes it hang, so run the suite under a time limit. An
      # adapter with a clock of its own defines a private +clock+ method that
      # returns it, in seconds.
      #
      # @example
      #   require "minitest/autorun"
      #   require "fuchikoma/runtime/scheduler/contract"
      #
      #   class MyAdapterTest < Minitest::Test
      #     include Fuchikoma::Runtime::Scheduler::Contract
      #
      #     def new_adapter = Fuchikoma::Runtime::Scheduler.default
      #   end
      module Contract
        include Waits
        include Behaviour
        include Interrupts
        include Limits

        private

        # The time the adapter's waits are measured in.
        def clock
          Process.clock_gettime(Process::CLOCK_MONOTONIC)
        end

        # Runs the block with a new adapter installed, then the event loop.
        def on_scheduler
          adapter = @adapter = new_adapter
          Fiber.set_scheduler(adapter)
          yield adapter
          adapter.run
        ensure
          Fiber.set_scheduler(nil)
        end

        # A fiber that waits lets the next one start before it goes on.
        def assert_yields
          events = []
          on_scheduler do
            Fiber.schedule do
              yield
              events << :waited
            end
            Fiber.schedule { events << :other }
          end

          assert_equal %i[other waited], events
        end

        # Yields both ends of a socket pair, and closes them.
        def with_sockets
          left, right = UNIXSocket.pair
          yield left, right
        ensure
          left&.close
          right&.close
        end
      end
    end
  end
end
