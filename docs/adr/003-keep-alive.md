# ADR 003: HTTP/1.1 persistent connections

| Field | Value |
|-------|-------|
| Status | Accepted |
| Date | 2026-12-27 |
| Decided by | Kevin Saison |

## Context

[ADR 002](002-http1-parsing-and-limits.md) closes a connection after each
response until keep-alive is added. The roadmap now has keep-alive in v0.1.0.
[RFC 9112, section 9](https://www.rfc-editor.org/rfc/rfc9112#section-9), makes
HTTP/1.1 connections persistent unless either side says `close`, and lets a
client send several requests without waiting (pipelining). On a connection that
is reused, a request cut at the wrong place becomes the next request.

## Decision

1. **An HTTP/1.1 connection stays open** unless the request has
   `Connection: close`, the response of the application has it, or the
   connection has served `max_requests` requests.
2. **An HTTP/1.0 connection always closes.** `Connection: keep-alive` from an
   HTTP/1.0 client is ignored.
3. **Any refused request closes the connection**, and the bytes after it are
   not read as requests. An error of the application is answered with 500 and
   does not close it: the request was read whole.
4. **`max_requests` is 1,000 by default**, changed through
   `config.runtime.http`. The last response says `Connection: close`.
5. **Between two requests, `idle_timeout` applies** (60 s by default), and the
   connection is closed without a response. The other time limits of ADR 002
   apply to each request.
6. **Pipelined requests are served one at a time**, in the order they arrive.
   The next one is not read before the response to the current one is written.

## Consequences

- A client that sends one request and reads until the end of the connection
  now waits for `idle_timeout`. It has to send `Connection: close` or read the
  length of the response.
- An idle connection holds a fiber and counts against `max_connections`. A
  client that keeps connections open can use them all up, as one that sends
  nothing already could.
- Graceful shutdown has to close the connections that are idle.
- The default of `max_requests` is a first proposal. No measurement on real
  traffic supports it.
- Nothing was tried behind a reverse proxy.

## Alternatives considered

- No limit on requests: a connection would stay on one process for as long as
  the client wants, which matters once there are several behind a balancer.
- Keep-alive for HTTP/1.0 clients that ask for it: RFC 9112 allows it, and it
  is one more framing to get right for few clients.
- Running pipelined requests at the same time and writing the responses in
  order: more memory per connection, and pipelining is little used.
