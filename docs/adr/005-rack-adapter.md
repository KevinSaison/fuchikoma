# ADR 005: the Rack 3 adapter

| Field | Value |
|-------|-------|
| Status | Accepted |
| Date | 2026-12-28 |
| Decided by | Kevin Saison |

## Context

The roadmap asks v0.1.0 for a Rack 3 adapter, and for "the Rack 3 core test
suite" to pass. Rack publishes no suite for servers. It has a
[specification](https://github.com/rack/rack/blob/v3.2.9/SPEC.rdoc) and
`Rack::Lint`, which checks it while requests run.
[`rack-conform`](https://github.com/socketry/rack-conform) is a third-party
suite that calls a running server over HTTP. The specification requires
servers to take streaming bodies, while the roadmap has streaming responses in
v0.1.1.

## Decision

1. **"The Rack 3 core test suite" means both**: `Rack::Lint` around the
   application in the tests of the project, on every run, and `rack-conform`
   run by hand before the release.
2. **The adapter does not depend on the `rack` gem.** `rack` is a development
   dependency only.
3. **The whole response body is read and closed, then sent.** A streaming body
   is taken the same way: what it writes is kept until it returns. Sending as
   it is written comes with streaming in v0.1.1.
4. **There is no hijacking, no `rack.protocol` and no
   `rack.response_finished`.** The specification makes each of them optional.
5. **Request headers that could mislead are dropped**: a name with an
   underscore, as [ADR 002](002-http1-parsing-and-limits.md) asks, and `Proxy`,
   which an application would read as `HTTP_PROXY`.
6. **A `Host` that is not an authority of RFC 3986 is refused** with 400, as
   `Rack::Lint` would reject the environment made from it.

## Consequences

- A body that never ends, such as server-sent events, holds its request and
  grows in memory until it is cancelled. Do not use it before v0.1.1.
- A streaming body that hands its stream to another task and returns cannot
  write later: the stream is closed.
- A file sent through `to_path` is read into memory, and reading a regular
  file holds the loop ([RFC 001](../../rfcs/001-fiber-runtime.md)).
- A request to upgrade to WebSocket is not refused by the adapter: what it gets
  depends on the application.
- Nothing was tried with Rails, Sinatra or a middleware of theirs. The roadmap
  has a compatibility matrix in v0.5.1.
- `rack.errors` is the standard error stream. What an application writes there
  is its own affair.

## Running rack-conform

It needs its own dependencies, from its repository. Serve its application with
Fuchikoma, then run its tests against that address:

```ruby
require "fuchikoma"
require "socket"
require "rack/conform"

adapter = Fuchikoma::Runtime::HTTP::RackAdapter.new(Rack::Conform::Application.new)
handler = Fuchikoma::Runtime::HTTP::Handler.new(&adapter)
listener = TCPServer.new("127.0.0.1", 9292)
Fuchikoma::Runtime.run(signals: true) do
  Fuchikoma::Runtime::Server.new(listener, &handler).start
end
```

```
RACK_CONFORM_ENDPOINT=http://127.0.0.1:9292 bundle exec sus
```

On 2026-12-28, with `rack` 3.2.9, `rack-conform` at commit `f7b96a7`, and Ruby
3.4.9 and 4.0.10 on Linux: 10 tests of 11 passed, also with `Rack::Lint` around
the application. The one that fails opens a WebSocket.

## Alternatives considered

- Refusing streaming bodies until v0.1.1: not conformant, for bodies that end.
- Sending as the body is written now: it needs chunked responses, which is the
  work of v0.1.1.
- A dependency on `rack` to build the environment: a runtime dependency for a
  few lines.
