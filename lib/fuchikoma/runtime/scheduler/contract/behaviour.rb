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

          def test_closing_twice_is_allowed
            adapter = new_adapter
            adapter.close

            assert_nil adapter.close
          end

          private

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
