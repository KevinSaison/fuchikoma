# frozen_string_literal: true

require "test_helper"
require "timeout"
require "fuchikoma/runtime/scheduler/contract"
require "fuchikoma/runtime/scheduler/deterministic"

module DeterministicSchedulerTests
  Deterministic = Fuchikoma::Runtime::Scheduler::Deterministic

  # The same contract as the default adapter, on virtual time.
  class ContractTest < Minitest::Test
    include Fuchikoma::Runtime::Scheduler::Contract

    def new_adapter = Deterministic.new(seed: Minitest.seed)

    private

    def clock = @adapter.now
  end

  class OrderTest < Minitest::Test
    def test_the_same_seed_gives_the_same_order
      (0...20).each { |seed| assert_equal interleaving(seed), interleaving(seed), "seed #{seed}" }
    end

    def test_other_seeds_give_other_orders
      assert_operator((0...20).map { |seed| interleaving(seed) }.uniq.size, :>, 5)
    end

    # The queue is filled at the very time the wait for it gives up, so that
    # seeds run the two in both orders.
    def test_a_wake_up_and_a_time_limit_due_together_leave_the_next_sleep_alone
      outcomes = (0...40).map { |seed| due_together(seed) }

      assert_equal [nil, :item], outcomes.map(&:first).uniq.sort_by(&:to_s)
      outcomes.each { |outcome| assert_in_delta 0.1, outcome.last }
    end

    # Ruby times these two on the real clock: virtual time must not run ahead
    # while it waits for that clock.
    def test_a_timed_pop_and_a_timed_push_end_at_their_virtual_time
      full = Thread::SizedQueue.new(1) << :item
      [-> { Thread::Queue.new.pop(timeout: 0.05) }, -> { full.push(:other, timeout: 0.05) }].each do |wait|
        times = []
        on_scheduler(0) { |adapter| Fiber.schedule { times << adapter.now unless wait.call } }

        assert_equal [0.05], times
      end
    end

    private

    # Tasks that sleep, take a lock, pass items and yield, in the order they ran.
    def interleaving(seed)
      order = []
      on_scheduler(seed) do
        lock = Thread::Mutex.new
        queue = Thread::Queue.new
        3.times { |task| Fiber.schedule { take_turns(task, lock, queue, order) } }
      end
      order
    end

    def take_turns(task, lock, queue, order)
      sleep(1)
      lock.synchronize { (sleep(1) && order) << "locked #{task}" }
      queue << task
      order << "popped #{queue.pop}"
    end

    def due_together(seed)
      outcome = nil
      on_scheduler(seed) do |adapter|
        queue = Thread::Queue.new
        Fiber.schedule { sleep(0.02) && queue.push(:item) }
        Fiber.schedule { outcome = pop_then_sleep(adapter, queue) }
      end
      outcome
    end

    # What the pop returned, and how long the sleep after it lasted.
    def pop_then_sleep(adapter, queue)
      item = queue.pop(timeout: 0.02)
      started = adapter.now
      sleep(0.1)
      [item, adapter.now - started]
    end

    def on_scheduler(seed)
      adapter = Deterministic.new(seed: seed)
      Fiber.set_scheduler(adapter)
      yield adapter
      adapter.run
    ensure
      Fiber.set_scheduler(nil)
    end
  end

  class VirtualTimeTest < Minitest::Test
    def test_a_long_sleep_takes_no_time
      started = real_time
      assert_equal 3600.0, run_for(3600)
      assert_operator real_time - started, :<, 1
    end

    def test_many_short_sleeps_wait_for_nothing
      started = real_time
      on_scheduler { Fiber.schedule { 1000.times { sleep(0.01) } } }

      assert_operator real_time - started, :<, 0.5
    end

    def test_a_time_limit_expires_on_virtual_time
      expired_at = nil
      on_scheduler do |adapter|
        Fiber.schedule do
          Timeout.timeout(5) { sleep(10) }
        rescue Timeout::Error
          expired_at = adapter.now
        end
      end

      assert_equal 5.0, expired_at
    end

    def test_a_thread_is_waited_for_before_time_moves
      value = nil
      on_scheduler do
        Fiber.schedule { value = Timeout.timeout(5) { Thread.new { sleep(0.05) && :done }.value } }
      end

      assert_equal :done, value
    end

    # One that never wakes anything costs one second of real time, not one for
    # each jump.
    def test_an_idle_thread_is_waited_for_once
      started = real_time
      on_scheduler do
        Fiber.schedule do
          idle = Thread.new { sleep }
          3.times { sleep(1) }
          idle.kill.join
        end
      end

      assert_operator real_time - started, :<, 2
    end

    private

    def run_for(duration)
      adapter = on_scheduler { Fiber.schedule { sleep(duration) } }
      adapter.now
    end

    def on_scheduler
      adapter = Deterministic.new(seed: 0)
      Fiber.set_scheduler(adapter)
      yield adapter
      adapter.run
      adapter
    ensure
      Fiber.set_scheduler(nil)
    end

    def real_time = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end
