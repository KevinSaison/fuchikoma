# frozen_string_literal: true

require "test_helper"
require "fuchikoma"

class CancellationWaitTest < Minitest::Test
  Runtime = Fuchikoma::Runtime

  def test_cancel_reaches_a_wait_on_a_queue_and_on_an_io
    reader, writer = IO.pipe
    Runtime.run do
      tasks = [Runtime.spawn { Thread::Queue.new.pop }, Runtime.spawn { reader.read(1) }]
      tasks.each(&:cancel)
      tasks.each { |task| assert_raises(Fuchikoma::TaskCancelled) { task.wait } }
    end
  ensure
    [reader, writer].each { |io| io&.close }
  end

  def test_cancel_reaches_a_wait_in_a_nested_fiber
    cleaned = []
    Runtime.run do
      task = Runtime.spawn do
        Enumerator.new { |yielder| yielder << sleeper(cleaned, :nested) }.next
      end
      task.cancel

      assert_raises(Fuchikoma::TaskCancelled) { task.wait }
    end

    assert_equal [:nested], cleaned
  end

  def test_a_wake_up_that_lost_to_a_cancellation_does_not_cut_the_cleanup_short
    queue = Thread::Queue.new
    cleaned = false
    Runtime.run do
      task = Runtime.spawn { pop_then_clean_up(queue) { cleaned = true } }
      cancel_then_wake(task, queue)

      assert_raises(Fuchikoma::TaskCancelled) { task.wait }
    end

    assert cleaned
  end

  def test_many_tasks_cancelled_at_once_are_all_stopped
    cleaned = []
    Runtime.run do
      tasks = Array.new(200) { Runtime.spawn { sleeper(cleaned, :one) } }
      tasks.each(&:cancel)
    end

    assert_equal 200, cleaned.size
  end

  private

  def sleeper(cleaned, name)
    sleep(10)
  ensure
    cleaned << name
  end

  def cancel_then_wake(task, queue)
    Runtime.spawn do
      sleep(0.01)
      task.cancel
      queue << :late
    end.wait
  end

  # Yields only if the cleanup slept for as long as it asked.
  def pop_then_clean_up(queue)
    queue.pop
  ensure
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    sleep(0.05)
    yield if Process.clock_gettime(Process::CLOCK_MONOTONIC) - started >= 0.04
  end
end
