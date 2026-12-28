# frozen_string_literal: true

require "test_helper"
require "fuchikoma"

class ShutdownTest < Minitest::Test
  Runtime = Fuchikoma::Runtime

  def test_tasks_that_end_in_time_are_not_cancelled
    value = Runtime.run do
      Runtime.shutdown
      Runtime.shutdown
      sleep(0.02)
      :done
    end

    assert_equal :done, value
  end

  def test_tasks_that_remain_are_cancelled_after_the_drain_timeout
    ran = false
    value = Runtime.run(drain_timeout: 0.02) do
      Runtime.shutdown
      sleep
    ensure
      ran = true
    end

    assert_nil value
    assert ran
  end

  def test_a_task_that_ignores_the_cancel_is_reported_and_given_up
    reports = []
    value = Runtime.run(on_error: report_to(reports), drain_timeout: 0, cancel_grace: 0) do
      Runtime.spawn(name: "stubborn") { ignore_cancels }
      Runtime.shutdown
    end

    assert_nil value
    assert_equal [["stubborn", Fuchikoma::TaskNotStopped]], reports
    refute_predicate Fiber, :scheduler
  end

  def test_the_loop_works_again_after_one_was_given_up
    Runtime.run(on_error: report_to([]), drain_timeout: 0, cancel_grace: 0) do
      Runtime.spawn { ignore_cancels }
      Runtime.shutdown
    end

    assert_equal(1, Runtime.run { 1 })
  end

  def test_a_failure_of_the_root_task_is_not_lost
    assert_raises(KeyError) do
      Runtime.run(on_error: report_to([]), drain_timeout: 0) do
        Runtime.spawn { sleep }
        Runtime.shutdown
        raise KeyError
      end
    end
  end

  def test_a_hook_added_after_the_request_is_called_at_once
    called = false
    Runtime.run do
      Runtime.shutdown
      Runtime.on_shutdown { called = true }

      assert called
    end
  end

  def test_shutdown_needs_a_loop
    assert_raises(Fuchikoma::Error) { Runtime.shutdown }
  end

  def test_the_times_are_checked
    assert_raises(Fuchikoma::ConfigurationError) { Runtime.run(drain_timeout: -1) { nil } }
    assert_raises(Fuchikoma::ConfigurationError) { Runtime.run(cancel_grace: "5") { nil } }
    refute_predicate Fiber, :scheduler
  end

  private

  def report_to(reports)
    ->(task, error) { reports << [task.name, error.class] }
  end

  def ignore_cancels
    loop do
      sleep(1)
    rescue Fuchikoma::Cancelled
      next
    end
  end
end
