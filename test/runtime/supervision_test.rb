# frozen_string_literal: true

require "test_helper"
require "fuchikoma"

class SupervisionTest < Minitest::Test
  Runtime = Fuchikoma::Runtime

  def test_an_error_nothing_waited_for_fails_the_parent
    assert_raises(KeyError) do
      Runtime.run { Runtime.spawn { sleep(0.01) && raise(KeyError) } }
    end
    assert_raises(KeyError) { Runtime.run { Runtime.spawn { raise KeyError } } }
  end

  def test_an_error_the_parent_rescued_does_not_fail_it
    value = Runtime.run do
      Runtime.spawn { raise KeyError }.wait
    rescue KeyError
      :rescued
    end

    assert_equal :rescued, value
  end

  def test_an_error_handler_that_raises_does_not_stop_the_loop
    handler = ->(_task, _error) { raise IOError }
    _out, err = capture_io do
      Runtime.run(on_error: handler) do
        Runtime.current_task.spawn(supervised: true) { raise KeyError }
        sleep(0.01)
      end
    end

    assert_match "the error handler failed with IOError", err
  end

  def test_a_supervised_task_reports_its_error_without_the_message
    value = nil
    _out, err = capture_io do
      value = Runtime.run do
        Runtime.current_task.spawn(name: "request", supervised: true) { raise KeyError, "secret" }
        :served
      end
    end

    assert_equal :served, value
    assert_match 'task "request" failed with KeyError', err
    refute_match "secret", err
  end
end
