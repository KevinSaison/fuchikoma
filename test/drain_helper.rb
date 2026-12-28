# frozen_string_literal: true

require "server_helper"

# Starts a server that a test drains.
module DrainHelper
  include ServerHelper

  HTTP = Fuchikoma::Runtime::HTTP

  private

  def http(wait: 0)
    HTTP::Handler.new do |request|
      sleep(wait)
      [200, {}, [request.path]]
    end
  end

  def get(path)
    "GET #{path} HTTP/1.1\r\nHost: a\r\n\r\n"
  end

  # Yields the port and the server.
  def draining(handler, **, &)
    failures = []
    on_error = ->(task, error) { failures << [task.name, error.class] }
    with_listener do |listener|
      Runtime.run(on_error: on_error) do
        yield_server(listener, handler, **, &)
      end
    end
    failures
  end

  def yield_server(listener, handler, **)
    server = Runtime::Server.new(listener, **, &handler).start
    Timeout.timeout(5) { yield listener.addr[1], server }
  ensure
    @clients&.each(&:close)
    server&.stop
  end

  # A request answered, so that the connection waits for the next.
  def served(port)
    client = connect(port)
    client.write(get("/1"))
    client.readpartial(1000)
    client
  end
end
