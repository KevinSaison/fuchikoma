# frozen_string_literal: true

require "test_helper"
require "fuchikoma"
require "drain_helper"

class ServerDrainTest < Minitest::Test
  include DrainHelper

  def test_an_idle_connection_ends_at_once
    failures = draining(http) do |port, server|
      client = served(port)
      silent = connect(port)
      sleep(0.01)
      server.drain

      assert_equal ["", ""], [client.read, silent.read]
    end

    assert_empty failures
  end

  def test_a_request_in_progress_is_answered_and_closes_the_connection
    draining(http(wait: 0.05)) do |port, server|
      client = connect(port)
      client.write(get("/1") + get("/2"))
      sleep(0.01)
      server.drain
      all = client.read

      assert_equal 1, all.scan("HTTP/1.1 200").size
      assert_includes all, "connection: close"
    end
  end

  def test_a_request_that_is_arriving_can_finish
    draining(http) do |port, server|
      client = connect(port)
      client.write("GET /1 HTTP/1.1\r\n")
      sleep(0.01)
      server.drain
      client.write("Host: a\r\n\r\n")

      assert client.read.start_with?("HTTP/1.1 200")
    end
  end

  def test_new_connections_are_refused_and_the_server_ends
    draining(http) do |port, server|
      server.drain
      server.wait

      assert_raises(Errno::ECONNREFUSED) { connect(port) }
    end
  end

  def test_a_full_server_can_drain
    draining(http, max_connections: 1) do |port, server|
      client = served(port)
      server.drain
      server.wait

      assert_empty client.read
    end
  end

  def test_the_shutdown_of_the_loop_drains_the_server
    with_listener do |listener|
      Runtime.run do
        Runtime::Server.new(listener, &http).start
        client = served(listener.addr[1])
        Runtime.shutdown

        assert_empty client.read
        client.close
      end

      assert_predicate listener, :closed?
    end
  end

  def test_a_block_of_its_own_is_told_that_it_is_draining
    states = []
    draining(noting(states)) do |port, server|
      connect(port)
      sleep(0.01)
      server.drain
      server.wait
    end

    assert_equal [false, nil, true], states
  end

  private

  def noting(states)
    lambda do |connection|
      states << connection.draining?
      states << connection.idle { connection.socket.gets }
      states << connection.draining?
    end
  end
end
