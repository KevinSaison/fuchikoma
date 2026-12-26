# frozen_string_literal: true

require "test_helper"
require "fuchikoma"

class CancellationTest < Minitest::Test
  Runtime = Fuchikoma::Runtime

  def test_a_parent_that_raises_cancels_its_children
    cleaned = []
    assert_raises(KeyError) do
      Runtime.run do
        Runtime.spawn { sleeper(cleaned, :child) }
        raise KeyError
      end
    end

    assert_equal [:child], cleaned
  end

  def test_cancel_reaches_children_and_runs_their_ensure_blocks
    cleaned = []
    Runtime.run do
      parent = Runtime.spawn do
        Runtime.spawn { sleeper(cleaned, :child) }
        sleeper(cleaned, :parent)
      end
      parent.cancel

      assert_raises(Fuchikoma::TaskCancelled) { parent.wait }
    end

    assert_equal %i[child parent], cleaned.sort
  end

  def test_cancel_reaches_a_task_that_waits_for_its_children
    cleaned = []
    Runtime.run do
      parent = Runtime.spawn { Runtime.spawn { sleeper(cleaned, :child) } && :block_done }
      parent.cancel

      assert_raises(Fuchikoma::TaskCancelled) { parent.wait }
    end

    assert_equal [:child], cleaned
  end

  def test_a_bare_rescue_does_not_swallow_a_cancellation
    rescued = false
    Runtime.run do
      task = Runtime.spawn { sleep_with_bare_rescue { rescued = true } }
      task.cancel

      assert_raises(Fuchikoma::TaskCancelled) { task.wait }
    end

    refute rescued
  end

  def test_a_task_that_cancels_itself_stops_at_its_next_wait
    steps = []
    Runtime.run do
      task = Runtime.spawn { cancel_myself_then_sleep(steps) }

      assert_raises(Fuchikoma::TaskCancelled) { task.wait }
    end

    assert_equal [:still_running], steps
  end

  private

  def sleeper(cleaned, name)
    sleep(10)
  ensure
    cleaned << name
  end

  def sleep_with_bare_rescue
    sleep(10)
  rescue # rubocop:disable Style/RescueStandardError
    yield
  end

  def cancel_myself_then_sleep(steps)
    sleep(0.01)
    Runtime.current_task.cancel
    steps << :still_running
    sleep(10)
    steps << :not_reached
  end
end
