# frozen_string_literal: true

require "test_helper"
require "fuchikoma"
require "server_helper"

# What accept can raise, which is hard to bring about with a real socket.
class ServerAcceptTest < Minitest::Test
  include ServerHelper

  # Raises the given errors in turn, then hands out one connection, then blocks.
  class FakeListener
    def initialize(connection, *errors)
      @connection = connection
      @errors = errors
    end

    def accept
      error = @errors.shift
      raise error if error

      @connection ? take : Thread::Queue.new.pop
    end

    def closed?
      false
    end

    private

    def take
      connection = @connection
      @connection = nil
      connection
    end
  end

  def test_a_lost_connection_is_skipped
    failures = accepted_after(Errno::ECONNABORTED, Errno::EPROTO)

    assert_empty failures
  end

  def test_it_waits_and_reports_once_when_file_descriptors_run_out
    failures = accepted_after(Errno::EMFILE, Errno::ENFILE)

    assert_equal [["accept", Errno::EMFILE]], failures
  end

  def test_an_error_it_does_not_know_fails_the_server
    listener = FakeListener.new(nil, Errno::EACCES)
    server = Runtime::Server.new(listener) { nil }

    assert_raises(Errno::EACCES) { Runtime.run { server.start.wait } }
  end

  private

  # The failures reported before the connection that follows the errors.
  def accepted_after(*errors)
    failures = []
    connection, peer = UNIXSocket.pair
    listener = FakeListener.new(connection, *errors.map(&:new))
    Runtime.run(on_error: ->(task, error) { failures << [task.name, error.class] }) do
      serve_one(listener, peer)
    end
    failures
  ensure
    peer&.close
  end

  def serve_one(listener, peer)
    server = Runtime::Server.new(listener) { |served| served.socket.write("served") }.start
    Timeout.timeout(5) { assert_equal "served", peer.read }
    server.stop
  end
end
