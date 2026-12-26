# frozen_string_literal: true

require "socket"
require "timeout"

# Runs a server around a block that talks to it.
module ServerHelper
  Runtime = Fuchikoma::Runtime

  private

  # Returns the name and error class of each failure that was reported.
  def serving(handler, **, &)
    failures = []
    on_error = ->(task, error) { failures << [task.name, error.class] }
    with_listener do |listener|
      Runtime.run(on_error: on_error) { run_server(listener, handler, **, &) }
    end
    failures
  end

  def run_server(listener, handler, **)
    server = Runtime::Server.new(listener, **, &handler).start
    Timeout.timeout(5) { yield listener.addr[1] }
  ensure
    @clients&.each(&:close)
    server&.stop
  end

  def with_listener
    listener = TCPServer.new("127.0.0.1", 0)
    yield listener
  ensure
    listener&.close
  end

  def connect(port)
    client = TCPSocket.new("127.0.0.1", port)
    (@clients ||= []) << client
    client
  end

  def ask(client, line = "hi")
    client.puts(line)
    client.gets
  end

  def echo(connection)
    while (line = connection.socket.gets)
      connection.socket.write(line)
    end
  end
end
