# frozen_string_literal: true

require "test_helper"
require "tempfile"
require_relative "../../bench/lib/bench/servers"

class BenchServersTest < Minitest::Test
  OPEN = 'require "socket"; TCPServer.new("127.0.0.1", ENV.fetch("PORT").to_i)'
  LISTEN = [RbConfig.ruby, "-e", "#{OPEN}; sleep"].freeze

  def free_port
    server = TCPServer.new("127.0.0.1", 0)
    server.addr[1].tap { server.close }
  end

  # A zombie that nothing has collected yet has already stopped.
  def alive?(pid)
    File.read("/proc/#{pid}/stat").sub(/\A.*\) /m, "").start_with?("Z") == false
  rescue Errno::ENOENT
    false
  end

  def test_runs_the_command_until_the_block_returns_then_stops_it
    port = free_port
    pid = Bench::Servers.run(port, { "PORT" => port.to_s }, LISTEN, timeout: 20) do |started|
      assert Bench::Servers.listening?(port)
      started
    end

    refute alive?(pid)
    refute Bench::Servers.listening?(port)
  end

  def test_refuses_a_port_that_is_already_in_use
    server = TCPServer.new("127.0.0.1", 0)
    error = assert_raises(Bench::Servers::Error) do
      Bench::Servers.run(server.addr[1], {}, LISTEN) { flunk "must not start" }
    end

    assert_match(/already in use/, error.message)
  ensure
    server&.close
  end

  def test_a_server_that_exits_early_is_reported
    port = free_port
    error = assert_raises(Bench::Servers::Error) do
      Bench::Servers.run(port, {}, [RbConfig.ruby, "-e", "exit 1"], timeout: 20) { flunk "must not run" }
    end

    assert_match(/stopped before listening/, error.message)
  end

  def test_a_server_that_never_listens_is_reported_and_stopped
    port = free_port
    log = Tempfile.new("sleep")
    error = assert_raises(Bench::Servers::Error) do
      Bench::Servers.run(port, {}, [RbConfig.ruby, "-e", "puts Process.pid; $stdout.flush; sleep"],
                         log: log.path, timeout: 1) { flunk }
    end

    assert_match(/after 1 s/, error.message)
    refute alive?(Integer(File.read(log.path)[/\d+/]))
  ensure
    log&.close!
  end

  def test_the_whole_group_is_stopped
    port = free_port
    log = Tempfile.new("group")
    # The pid is written before the port opens: the port is what the run waits for.
    script = "child = spawn('sleep 60'); puts child; $stdout.flush; #{OPEN}; sleep"
    child = Bench::Servers.run(port, { "PORT" => port.to_s }, [RbConfig.ruby, "-e", script], log: log.path) do
      Integer(File.read(log.path)[/\d+/])
    end
    sleep 0.2

    refute alive?(child)
  ensure
    log&.close!
  end

  def test_memory_counts_a_process_and_its_children
    skip "needs /proc" unless File.directory?("/proc/self")
    pid = spawn(RbConfig.ruby, "-e", 'spawn("sleep 30"); sleep 30', pgroup: true)
    sleep 0.5

    assert_operator Bench::Servers.tree(pid).size, :>=, 2
    assert_operator Bench::Servers.rss_kb(pid), :>, 0
  ensure
    Bench::Servers.stop(pid) if pid
  end

  def test_memory_of_a_missing_process_is_zero
    assert_equal 0, Bench::Servers.rss_kb((2**22) - 1)
  end
end
