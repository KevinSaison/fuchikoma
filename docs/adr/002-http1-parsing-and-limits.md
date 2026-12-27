# ADR 002: HTTP/1.1 parsing and default limits

| Field | Value |
|-------|-------|
| Status | Accepted |
| Date | 2026-12-27 |
| Decided by | Kevin Saison |

## Context

The server reads bytes that anyone can send, on a loop that all clients share.
[RFC 001](../../rfcs/001-fiber-runtime.md) asks for size and time limits on
parsers and leaves the protocols out of its scope.
[RFC 9112](https://www.rfc-editor.org/rfc/rfc9112) defines HTTP/1.1. It lets a
server accept some malformed input. Two servers that read the same bytes
differently make request smuggling possible.

## Decision

1. **Fuchikoma has its own parser**, in Ruby, with no new dependency.
2. **It refuses rather than repairs.** A bare CR or LF, a space before a colon,
   a folded line, a repeated Host or Content-Length, and Content-Length with
   Transfer-Encoding are answered with 400. The only transfer coding is
   `chunked`; another one is answered with 501.
3. **A refused request gets a status and no body**, and nothing the client sent
   is logged.
4. **The default limits**, changed through `config.runtime.http`:

   | Limit | Default |
   |-------|---------|
   | Request line | 8,192 bytes |
   | Header section, and trailer section | 32,768 bytes, 100 lines |
   | Body | 1,048,576 bytes |
   | Chunks of one body | 1,024, plus one for each 64 bytes of the body limit |
   | First byte | 60 s |
   | Head, after the first byte | 10 s |
   | Body | 30 s |
   | Response | 30 s |

5. **A time limit covers a whole part**, not each read, so that sending one byte
   at a time does not extend it.
6. **Each response closes its connection** until keep-alive is added, by a later
   commit of v0.1.0.

## Consequences

- A client that some servers tolerate, such as one ending lines with a bare LF,
  is refused.
- A body is held in memory until the application has answered, and so is the
  response. Streaming comes in v0.1.1.
- The limits are a first proposal. No measurement on real traffic supports
  them.
- The parser has not been fuzzed at length. The roadmap has that before the
  public beta.
- Field names with an underscore are kept. The Rack adapter must not let
  `x_forwarded_for` pass for `x-forwarded-for`.

## Alternatives considered

- A native parser, such as `llhttp` through a gem: faster, but a second runtime
  dependency, which needs an RFC, and a C extension.
- WEBrick's parser: it reads from a blocking IO its own way, and would add a
  dependency.
- Accepting what RFC 9112 allows to accept: more lenient, and one more place
  where a proxy in front could disagree.
