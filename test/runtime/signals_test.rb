# frozen_string_literal: true

require "test_helper"
require "fuchikoma"
require "rbconfig"

class SignalsTest < Minitest::Test
  Runtime = Fuchikoma::Runtime

  def test_int_and_term_shut_the_loop_down_and_the_handlers_come_back
    %w[INT TERM].each do |name|
      handler, asked = with_handler(name) { signal_the_loop(name) }

      assert asked, name
      assert handler, name
    end
  end

  def test_the_handlers_come_back_without_a_signal
    mine = proc {}
    previous = Signal.trap("TERM", mine)
    Runtime.run(signals: true) { sleep(0.01) }

    assert_same mine, Signal.trap("TERM", previous)
  end

  def test_signals_are_left_alone_unless_asked
    mine = proc {}
    previous = Signal.trap("TERM", mine)
    Runtime.run do
      assert_same mine, Signal.trap("TERM", mine)
    end

    Signal.trap("TERM", previous)
  end

  # In a process of its own, which the second signal kills.
  def test_a_second_signal_stops_a_loop_that_is_blocked
    script = <<~RUBY
      require "fuchikoma"
      Fuchikoma::Runtime.run(signals: true) do
        $stdout.puts("ready")
        $stdout.flush
        loop {}
      end
    RUBY
    status = stop_twice(spawn_ruby(script))

    assert_equal Signal.list.fetch("TERM"), status.termsig
  end

  private

  # Gives whether the handler set before the block is back after it, and what
  # the block returned.
  def with_handler(name)
    mine = proc {}
    previous = Signal.trap(name, mine)
    value = yield
    [mine.equal?(Signal.trap(name, previous)), value]
  end

  def signal_the_loop(name)
    asked = false
    Runtime.run(signals: true) do
      Runtime.on_shutdown { asked = true }
      Process.kill(name, Process.pid)
      sleep(0.05)
    end
    asked
  end

  def spawn_ruby(script)
    IO.popen([RbConfig.ruby, *$LOAD_PATH.map { |path| "-I#{path}" }, "-e", script], err: File::NULL)
  end

  def stop_twice(io)
    assert_equal "ready\n", io.gets
    Process.kill("TERM", io.pid)
    sleep(0.2)
    Process.kill("TERM", io.pid)
    Timeout.timeout(5) { Process.wait2(io.pid).last }
  rescue Timeout::Error
    Process.kill("KILL", io.pid)
    raise
  ensure
    io.close
  end
end
