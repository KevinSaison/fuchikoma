# frozen_string_literal: true

# The hello scenario on Fuchikoma, on its own server, with its default limits.
# Fuchikoma has no router yet, so the block compares the path itself. That is
# less work than the other applications do: see ../../METHODOLOGY.md.

require "fuchikoma"
require "socket"

abort "Fuchikoma runs in one process: BENCH_WORKERS must be 1" unless ENV.fetch("BENCH_WORKERS") == "1"

hello = Fuchikoma::Runtime::HTTP::Handler.new do |request|
  if request.request_method == "GET" && request.path == "/hello"
    [200, { "content-type" => "text/plain" }, ["Hello, World!"]]
  else
    [404, {}, []]
  end
end

listener = TCPServer.new(ENV.fetch("BENCH_HOST"), Integer(ENV.fetch("PORT")))
# The backlog that Puma asks for.
listener.listen(1024)
# The selector of io-event depends on the machine, and ends in the log of the run.
warn "fuchikoma: io-event selector #{IO::Event::Selector.default}"

Fuchikoma::Runtime.run(signals: true) do
  Fuchikoma::Runtime::Server.new(listener, &hello).start
end
