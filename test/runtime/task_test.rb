# frozen_string_literal: true

require "test_helper"
require "fuchikoma"
require "timeout"

class TaskTest < Minitest::Test
  Runtime = Fuchikoma::Runtime

  def test_run_returns_the_value_once_every_task_has_finished
    done = []
    value = Runtime.run do
      Runtime.spawn { sleep(0.02) && (done << :child) }
      :root
    end

    assert_equal :root, value
    assert_equal [:child], done
  end

  def test_run_raises_the_error_of_the_root_task
    assert_raises(KeyError) { Runtime.run { raise KeyError } }
    assert_nil Fiber.scheduler
  end

  def test_spawn_outside_run_and_run_inside_run_raise
    assert_raises(Fuchikoma::Error) { Runtime.spawn { nil } }
    Runtime.run { assert_raises(Fuchikoma::Error) { Runtime.run { nil } } }
  end

  def test_tasks_wait_concurrently
    order = []
    Runtime.run do
      slow = Runtime.spawn { sleep(0.04) && (order << :slow) }
      fast = Runtime.spawn { sleep(0.01) && (order << :fast) }
      [slow, fast].each(&:wait)
    end

    assert_equal %i[fast slow], order
  end

  def test_wait_returns_the_value_or_raises_the_error
    Runtime.run do
      assert_equal 42, Runtime.spawn { 42 }.wait
      failing = Runtime.spawn { raise KeyError }

      assert_raises(KeyError) { failing.wait }
      assert_predicate failing, :finished?
    end
  end

  def test_cancelling_a_finished_task_does_nothing
    Runtime.run do
      task = Runtime.spawn { 1 }
      task.cancel

      assert_equal 1, task.wait
    end
  end

  def test_a_time_limit_around_wait_leaves_the_task_running
    Runtime.run do
      task = Runtime.spawn { sleep(0.05) && :late }

      assert_raises(Timeout::Error) { Timeout.timeout(0.01) { task.wait } }
      assert_equal :late, task.wait
    end
  end

  def test_a_task_cannot_wait_for_itself
    Runtime.run { assert_raises(Fuchikoma::Error) { Runtime.current_task.wait } }
  end

  def test_a_child_sees_the_fiber_storage_of_its_parent_and_cannot_change_it
    Runtime.run do
      Fiber[:request_id] = "a"
      seen = Runtime.spawn do
        value = Fiber[:request_id]
        Fiber[:request_id] = "b"
        value
      end.wait

      assert_equal "a", seen
      assert_equal "a", Fiber[:request_id]
    end
  end

  def test_fast_fallback_is_off_while_the_loop_runs
    skip "this Ruby has no fast fallback" unless Socket.respond_to?(:tcp_fast_fallback)

    before = Socket.tcp_fast_fallback
    Runtime.run { refute Socket.tcp_fast_fallback }

    assert_equal before, Socket.tcp_fast_fallback
  end
end
