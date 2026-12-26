# frozen_string_literal: true

module Fuchikoma
  module Runtime
    module Scheduler
      module Contract
        # Errors, lifetime and load.
        module Behaviour
          def test_the_adapter_has_every_required_method
            adapter = new_adapter

            assert_empty Scheduler.missing_methods(adapter)
          ensure
            adapter&.close
          end

          def test_sleeping_fibers_wake_in_the_order_of_their_delays
            order = []
            on_scheduler do
              [0.03, 0.01, 0.02].each { |delay| Fiber.schedule { order.push(delay) if sleep(delay) } }
            end

            assert_equal [0.01, 0.02, 0.03], order
          end

          def test_an_error_that_no_fiber_rescues_comes_out_of_run
            error = assert_raises(RuntimeError) do
              on_scheduler { Fiber.schedule { sleep(0.01) && raise("boom") } }
            end

            assert_equal "boom", error.message
          end

          def test_replacing_the_scheduler_runs_the_waiting_fibers
            finished = false
            Fiber.set_scheduler(new_adapter)
            Fiber.schedule { finished = sleep(0.01) }
            Fiber.set_scheduler(nil)

            assert finished
          end

          # Accepts, serves and closes enough connections to bring out a crash
          # that a single one does not.
          def test_many_connections_are_served_and_closed
            served = 0
            TCPServer.open("127.0.0.1", 0) do |server|
              on_scheduler do
                Fiber.schedule { 500.times { echo_one_line(server.accept) } }
                500.times { Fiber.schedule { served += 1 if ask(server.addr[1]) == "ping\n" } }
              end
            end

            assert_equal 500, served
          end

          # Ruby keeps no reference that the garbage collector sees to a fiber
          # that waits for a Queue, a Mutex or a thread. The adapter must.
          def test_a_waiting_fiber_is_not_garbage_collected
            fibers = ObjectSpace::WeakMap.new
            queue = Thread::Queue.new
            on_scheduler do
              100.times { |index| fibers[index] = Fiber.schedule { queue.pop } }
              GC.start

              assert_equal 100, fibers.size
              Fiber.schedule { 100.times { queue << :go } }
            end
          end

          # The wait times out after it was woken and before the loop got to the
          # wake-up, which must then be dropped.
          def test_a_wake_up_left_by_timeout_does_not_end_the_next_sleep
            slept = sleep_after_late_wake_up do |queue|
              Timeout.timeout(0.02) { queue.pop }
            rescue Timeout::Error
              nil
            end

            assert_operator slept, :>=, 0.09
          end

          def test_a_wake_up_left_by_a_timed_pop_does_not_end_the_next_sleep
            slept = sleep_after_late_wake_up { |queue| queue.pop(timeout: 0.02) }

            assert_operator slept, :>=, 0.09
          end

          def test_closing_twice_is_allowed
            adapter = new_adapter
            adapter.close

            assert_nil adapter.close
          end

          private

          # Runs the wait of the block on a queue that is filled just before the
          # time of the wait runs out, then returns how long a sleep of 0.1
          # second lasted.
          def sleep_after_late_wake_up(&wait)
            slept = 0.0
            queue = Thread::Queue.new
            on_scheduler do
              Fiber.schedule { sleep(0.01) && queue.push(:late) }
              Fiber.schedule { wait.call(queue).then { slept = seconds_asleep(0.1) } }
              keep_the_loop_busy(0.05)
            end
            slept
          end

          def seconds_asleep(duration)
            started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
            sleep(duration)
            Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
          end

          # Without giving the loop a chance to run, so that both timers are due.
          def keep_the_loop_busy(seconds)
            deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
            nil while Process.clock_gettime(Process::CLOCK_MONOTONIC) < deadline
          end

          def echo_one_line(peer)
            Fiber.schedule do
              peer.write(peer.readline)
              peer.close
            end
          end

          def ask(port)
            TCPSocket.open("127.0.0.1", port) do |socket|
              socket.puts("ping")
              socket.read
            end
          end
        end
      end
    end
  end
end
