# frozen_string_literal: true

module Fuchikoma
  module Runtime
    module Scheduler
      module Contract
        # Interrupting the fibers of a task.
        module Interrupts
          # What the tests raise in a fiber.
          class Interrupted < StandardError
          end
          private_constant :Interrupted

          def test_an_interrupt_reaches_only_the_fibers_waiting_under_its_tag
            outcomes = []
            on_scheduler do |adapter|
              %i[cancelled other].each { |tag| Fiber.schedule { outcomes << sleep_tagged(tag) } }
              adapter.interrupt_tagged(:cancelled, Interrupted.new)
            end

            assert_equal %i[interrupted slept], outcomes
          end

          private

          def sleep_tagged(tag)
            Fiber[Scheduler::TAG] = tag
            sleep(0.02)
            :slept
          rescue Interrupted
            :interrupted
          end
        end
      end
    end
  end
end
