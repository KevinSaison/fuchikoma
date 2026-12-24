# frozen_string_literal: true

module Fuchikoma
  module Runtime
    module Scheduler
      module Contract
        # One test for each row of the "what yields" table of RFC 001.
        module Waits
          def test_sleep_yields
            assert_yields { sleep 0.01 }
          end

          def test_reading_a_pipe_yields
            IO.pipe do |reader, writer|
              assert_yields do
                Thread.new { sleep(0.05) && writer.write("x") }
                assert_equal "x", reader.read(1)
              end
            end
          end

          def test_reading_and_writing_a_socket_yields
            data = "x" * (4 << 20)
            received = nil
            with_sockets do |left, right|
              on_scheduler do
                Fiber.schedule { received = right.read(data.bytesize) }
                Fiber.schedule { left.write(data) }
              end
            end

            assert_equal data.bytesize, received.bytesize
          end

          def test_connecting_and_accepting_on_an_ip_address_work
            answer = nil
            TCPServer.open("127.0.0.1", 0) do |server|
              on_scheduler do
                Fiber.schedule { server.accept.tap { |peer| peer.write("hello") }.close }
                Fiber.schedule { TCPSocket.open("127.0.0.1", server.addr[1]) { |socket| answer = socket.read } }
              end
            end

            assert_equal "hello", answer
          end

          def test_io_select_yields
            IO.pipe do |reader, _writer|
              # IO.select is the call under test here.
              assert_yields { assert_nil IO.select([reader], nil, nil, 0.05) } # rubocop:disable Lint/IncompatibleIoSelectWithFiberScheduler
            end
          end

          def test_process_wait_yields
            assert_yields { Process.wait(Process.spawn("sleep 0.05")) }
          end

          def test_system_and_backticks_yield
            assert_yields { assert system("sleep 0.05") }
            assert_yields { assert_equal "out\n", `sleep 0.05; echo out` }
          end

          def test_a_contended_mutex_yields # rubocop:disable Metrics/MethodLength
            mutex = Mutex.new
            order = []
            on_scheduler do
              Fiber.schedule do
                mutex.synchronize do
                  sleep 0.02
                  order << :holder
                end
              end
              Fiber.schedule { mutex.synchronize { order << :waiter } }
              Fiber.schedule { order << :other }
            end

            assert_equal %i[other holder waiter], order
          end

          def test_queue_pop_yields_until_another_thread_pushes
            queue = Queue.new
            assert_yields do
              Thread.new { sleep(0.05) && queue.push(:item) }
              assert_equal :item, queue.pop
            end
          end

          def test_thread_join_and_value_yield
            assert_yields { Thread.new { sleep 0.05 }.join }
            assert_yields { assert_equal 1, Thread.new { sleep(0.05) && 1 }.value }
          end

          def test_resolving_a_name_yields
            assert_yields { refute_empty Addrinfo.getaddrinfo("localhost", 80) }
          end

          def test_timeout_interrupts_a_wait
            error = nil
            on_scheduler do
              Fiber.schedule do
                Timeout.timeout(0.02) { sleep 5 }
              rescue Timeout::Error => e
                error = e
              end
            end

            assert_instance_of Timeout::Error, error
          end
        end
      end
    end
  end
end
