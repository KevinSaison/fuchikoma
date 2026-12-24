# frozen_string_literal: true

module Fuchikoma
  module Runtime
    module Scheduler
      module Contract
        # Time limits and closed IOs, some of which depend on the Ruby version.
        module Limits
          def test_a_cancelled_time_limit_does_not_fire_later
            finished = false
            on_scheduler do
              Fiber.schedule do
                Timeout.timeout(0.02) { sleep 0.001 }
                sleep 0.05
                finished = true
              end
            end

            assert finished
          end

          def test_a_time_limit_reaches_a_wait_in_a_nested_fiber
            caught = false
            on_scheduler do
              Fiber.schedule do
                numbers = Enumerator.new { |out| out << sleep(5) }
                Timeout.timeout(0.02) { numbers.next }
              rescue Timeout::Error
                caught = true
              end
            end

            assert caught
          end

          def test_the_timeout_of_an_io_is_enforced
            IO.pipe do |reader, _writer|
              reader.timeout = 0.02

              assert_raises(IO::TimeoutError) { on_scheduler { Fiber.schedule { reader.read(1) } } }
            end
          end

          def test_waiting_for_an_io_returns_when_the_time_runs_out
            ready = :unset
            IO.pipe do |reader, _writer|
              on_scheduler { Fiber.schedule { ready = reader.wait_readable(0.02) } }
            end

            assert_nil ready
          end

          # Ruby 3.4 does not tell the scheduler that an IO was closed, so there
          # the waiting fiber is never woken.
          def test_closing_an_io_wakes_the_fiber_that_reads_it
            skip "needs Ruby 4.0" if RUBY_VERSION < "4.0"

            IO.pipe do |reader, _writer|
              assert_raises(IOError) { close_while_reading(reader) }
            end
          end

          private

          def close_while_reading(reader)
            on_scheduler do
              Fiber.schedule { reader.read(1) }
              Fiber.schedule { reader.close }
            end
          end
        end
      end
    end
  end
end
