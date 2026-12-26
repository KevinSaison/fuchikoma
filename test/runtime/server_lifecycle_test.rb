# frozen_string_literal: true

require "test_helper"
require "fuchikoma"
require "server_helper"

# Starting and stopping a server.
class ServerLifecycleTest < Minitest::Test
  include ServerHelper

  def test_stop_leaves_open_connections_to_finish
    with_listener do |listener|
      server = Runtime::Server.new(listener, &method(:echo))
      Runtime.run { stop_while_connected(server, listener.addr[1]) }
    end
  end

  def test_stop_works_while_the_server_is_at_its_limit
    serving(method(:echo), max_connections: 1) do |port|
      ask(connect(port))
    end
  end

  def test_stop_right_after_start_stops_accepting
    with_listener do |listener|
      Runtime.run do
        server = Runtime::Server.new(listener) { nil }.start
        server.stop
        Timeout.timeout(1) { server.wait }
      end
    end
  end

  def test_cancelling_the_task_around_a_server_closes_its_connections
    with_listener do |listener|
      Runtime.run do
        around = Runtime.spawn { Runtime::Server.new(listener, &method(:echo)).start.wait }
        client = connect(listener.addr[1])
        ask(client)
        around.cancel

        assert_nil Timeout.timeout(1) { client.gets }
      end
    end
  end

  def test_a_connection_may_stop_the_server
    with_listener do |listener|
      server = nil
      server = Runtime::Server.new(listener) { server.stop }
      Runtime.run do
        server.start
        connect(listener.addr[1])
        server.wait
      end
    end
  end

  def test_the_server_stops_when_its_listener_is_closed
    skip "Ruby 3.4 does not wake a fiber when its IO is closed" if RUBY_VERSION < "4.0"

    with_listener do |listener|
      Runtime.run do
        server = Runtime::Server.new(listener) { nil }.start
        listener.close
        server.wait
      end
    end
  end

  def test_a_server_needs_a_block_and_starts_once
    with_listener do |listener|
      assert_raises(ArgumentError) { Runtime::Server.new(listener) }
      Runtime.run do
        server = Runtime::Server.new(listener) { nil }.start

        assert_raises(Fuchikoma::Error) { server.start }
        server.stop
      end
    end
  end

  private

  def stop_while_connected(server, port)
    server.start
    client = connect(port)
    ask(client)
    server.stop

    assert_equal "still here\n", ask(client, "still here")
    client.close
    server.wait
  end
end
