# Changelog

All notable changes to Fuchikoma are recorded in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and the project follows [Semantic Versioning](https://semver.org/). Before
1.0.0, a minor release may change the API, with a note in this file.

## [Unreleased]

### Added

- HTTP/2 on the same `Runtime::HTTP::Handler`, as
  [RFC 007](rfcs/007-http2.md) proposes. A connection that opens with the
  HTTP/2 preface is served as HTTP/2, one task for each stream. The application
  sees the same `Request`, with version `"2"`. There is no TLS yet, so only a
  client that knows in advance that the server speaks HTTP/2 uses it (`curl
  --http2-prior-knowledge`). Browsers do not, and there is no upgrade from
  HTTP/1.1.
- `config.runtime.http` has four new settings: `http2`,
  `max_concurrent_streams`, `max_stream_resets` and `max_connection_body`.
- `http-2` is the second runtime dependency.
- `Runtime::Server::Connection#on_drain`, for a protocol that has its own way
  to end a connection.

### Changed

- A response no longer passes on the `keep-alive`, `proxy-connection`, `te` and
  `upgrade` headers of the application, on HTTP/1.1 as on HTTP/2.
- A connection that opens with the HTTP/2 preface was refused with 505. Set
  `config.runtime.http.http2 = false` for that behaviour.

### Known gaps

- Request and response bodies are held whole. There is no streaming yet.
- A request with `te: trailers`, which gRPC clients send, ends the connection.
- A malformed request, or a header section above `max_header_bytes`, ends the
  whole connection, not only its stream.
- No `CONNECT`, no server push, and priorities are ignored.

## [0.1.0] - 2026-12-30

The first release with framework code. Gate A is still open and the project has
a single maintainer. This release is not ready for production. It was made
before the decision on [RFC 006](rfcs/006-phase-1-before-gate-a.md), against
the rules of the project: that RFC is still open for comment.

### Added

- Fuchikoma in the `hello` scenario of the benchmark harness, in
  `bench/apps/fuchikoma/`, and in no other scenario yet. It has no router, so
  its figure does not compare a framework with a framework. The methodology is
  now version 2. No report has been published.
- `require "fuchikoma"`, with `Fuchikoma::Application` and a typed
  configuration object. `config.runtime` holds the six settings of
  [RFC 001](rfcs/001-fiber-runtime.md) with its defaults, and a wrong value
  raises `Fuchikoma::ConfigurationError` where it is assigned. The
  runtime does not read an application's configuration yet, and an application
  does not serve requests by itself: `Runtime::Server` does.
- A scheduler adapter interface, `Fuchikoma::Runtime::Scheduler`, with a
  default adapter on `io-event` and contract tests that another adapter can
  include. `io-event` is the first runtime dependency. The
  runtime uses it, an application object does not.
- `Fuchikoma::Testing.run`, from `require "fuchikoma/testing"`: the loop on a
  deterministic scheduler, where a seed orders the ready fibers and time is
  virtual, as [ADR 006](docs/adr/006-deterministic-test-scheduler.md)
  records. `Runtime.run` takes a `scheduler:`. There is no RSpec or request
  helper.
- Supervised tasks, as [RFC 001](rfcs/001-fiber-runtime.md) describes them:
  `Fuchikoma::Runtime.run` starts the loop, `Fuchikoma::Runtime.spawn` starts a
  child task, and a task can be waited for and cancelled. `offload`, the stall
  watchdog and the deadlock report of the RFC are not written.
- `Fuchikoma::Runtime::Server`, which serves each connection of a listening
  socket in its own task, and each request made through it in another, up to
  `max_connections`. It does not cancel a request whose client went away, and
  does not yet read `config.runtime`.
- `Fuchikoma::Runtime::HTTP::Handler`, which reads the HTTP/1.1 requests of a
  connection, calls a block with each and writes the response. Malformed requests are refused, and sizes and times are limited through
  `config.runtime.http`, as
  [ADR 002](docs/adr/002-http1-parsing-and-limits.md) records. There is no
  streaming and no TLS yet.
- Keep-alive: a connection serves one request after the other, up to
  `config.runtime.http.max_requests`, as
  [ADR 003](docs/adr/003-keep-alive.md) records.
- Graceful shutdown: `Fuchikoma::Runtime.shutdown`, and SIGINT and SIGTERM with
  `Runtime.run(signals: true)`. Servers stop accepting and close their idle
  connections, the other requests are answered, and what remains after
  `drain_timeout` is cancelled, as
  [ADR 004](docs/adr/004-graceful-shutdown.md) records.
- `Fuchikoma::Runtime::HTTP::RackAdapter`, which runs a Rack 3 application
  behind the handler, as [ADR 005](docs/adr/005-rack-adapter.md) records. A
  response is read whole before it is sent, and there is no hijacking or
  WebSocket.
- The default adapter keeps a reference to every fiber that waits: resuming a
  fiber that was garbage-collected crashes Ruby.
- Known limits of the default adapter: blocking operations are offloaded only
  where `io-event` builds `IO::Event::WorkerPool`, which leaves out Ruby 3.4,
  and on Ruby 3.4 closing an IO does not wake a fiber that waits on it.

### Known gaps

- `rack-conform`, at commit `f7b96a7`, passes 10 of its 11 checks against the
  adapter. The one that fails is WebSocket, which is not supported.
- No router, schema, data layer, HTTP/2, TLS or streaming.
- Fuchikoma is in the benchmark harness, but no report has been published, so
  no speed claim is made.
- No person other than the author has reviewed the code.

### Fixed

- RFC 000 to 005 now record the decision that the RFC index already listed,
  including that the 14-day comment period did not run. RFC 000 is listed as
  "Accepted", as the founding period rules ask.

## [0.0.6] - 2026-12-20

Documentation only. There is no framework code in this release, and **gate A
is still open**: the project has one maintainer, no steering group and no
fiscal host. The version number does not mean the gate was passed.

### Added

- `docs/ROADMAP.md`: the release-by-release roadmap, with what is delivered,
  what is still open, and the deviations from the original plan. Those
  deviations were decided by the maintainer alone under RFC 000 and did not go
  through an RFC.
- `docs/ANNOUNCEMENT.md`: where the project stands and what help it needs.

### Changed

- README: status banner and links to the two documents above.

### Known gaps

- No benchmark was re-run for this release and the 0.0.4 report is still
  unpublished. This is a documented exception to the RELEASING.md checklist
  for a docs-only release.
- The name "Fuchikoma" has no recorded trademark check yet.

## [0.0.5] - 2026-12-18

Contributor experience. There is still no framework code: this release makes it
easier to start working on the repository, and writes down where to ask
questions and how decisions about the Ruby versions are made. The gem changes
only in its version.

### Added

- A development image and a dev container in `.devcontainer/`, documented in
  CONTRIBUTING.md. A CI job builds the image, then runs `bin/setup` and the
  whole suite in it with a limit of 10 minutes.
- Architecture decision records in `docs/adr/`, with ADR 001 for the Ruby
  version policy and a test that keeps the files naming a Ruby version in
  agreement.
- A `.gitattributes` file that checks files out with LF line endings, so that
  scripts run in the development container from a Windows checkout.
- A public forum (GitHub Discussions) and chat (Zulip), linked from the
  README, CONTRIBUTING.md and the new issue page. The monthly contributor call
  that was announced as planned is postponed, with no date.
- A [guide](docs/good-first-issues.md) to the `good first issue` label: how to
  take such a task, and when maintainers add the label.

### Fixed

- The RFC 001 probe starts its own lock holder and waits until the lock is
  taken before it measures `File#flock`. It no longer needs the `flock`
  command. With a fixed delay, a holder that started slowly made the row read
  0.00 s. Reported by @michaelraeber in #12.

## [0.0.4] - 2026-12-10

Benchmark harness. There is still no framework code: this release adds the
tools that will measure it, and the rules that a published comparison has to
follow. The harness is not part of the gem, which changes only in its version.

### Added

- The benchmark harness in `bench/`: four scenarios (hello world, JSON
  response, 200 ms slow upstream and 10,000 routes), the slow upstream they use,
  and `bench/bin/check`, which verifies that an application answers them as
  specified. It is not part of the gem.
- Reference applications for the four scenarios in `bench/apps/`: Rails 8.1.4.1
  (API only), Rage 1.29.1, Roda 3.110.0 and Hanami 3.0.3, each with a pinned
  `Gemfile`. `bench/bin/serve` runs one in production mode and
  `bench/bin/conform` checks all of them against the scenarios.
- A load generator and a runner for the benchmark harness: `bench/load/load.lua`
  for wrk, `bench/bin/load` to measure one running application, and
  `bench/bin/run`, which measures every application and scenario with a fresh
  process, a check and a warm-up, and writes `results.json`.
- A Docker image and Compose file in `bench/docker/` with Ruby, wrk and the
  gems of the four applications. They have been validated with
  `docker compose config` only.
- The `Bench` workflow, which runs the benchmarks every night in the Docker
  image and stores `results.json` as a workflow artifact and on the
  `bench-results` branch, with `.github/scripts/store-bench-results.sh` to do
  it. It has not run on GitHub yet.
- `bench/bin/report`, which renders one or more `results.json` files as a
  static HTML page with no script: results by scenario, machine, load settings,
  gem versions, the limits of the method and, from two runs on, a history. The
  nightly workflow adds the page to its artifact.
- `warmup_seconds` in every measurement of `results.json`.
- `bench/METHODOLOGY.md`: how a measurement is made, the warm-up rules, what a
  published report must contain and may claim, how to reproduce a run with or
  without Docker, and the known limits. The release checklist refers to it.
- The `bench` commit scope in `CONTRIBUTING.md`.

### Changed

- `RELEASING.md` explains more clearly how to verify the release artifacts
  (contributed by NginxL, #11) and gives corrected steps to rebuild a published
  gem byte for byte (contributed by michaelraeber, #16).
- `bench/README.md` no longer lists the upstream connection policy as open:
  every application opens a new connection for each call, and none uses a pool.

### Fixed

- The description of wrk's `status` counter in `bench/README.md`: wrk counts the
  answers with a status of 400 or more, not every answer that is not `200`.

### Notes

- The harness has been run only on development machines and on shared
  GitHub-hosted runners, whose figures are not a comparison. A public report
  made on a machine whose hardware is stated, following `bench/METHODOLOGY.md`,
  is published separately from this release. Until it exists, nothing in this
  repository claims that one framework is faster than another.
- The release checklist now asks for the benchmarks to be re-run and the report
  published according to `bench/METHODOLOGY.md`.

## [0.0.3] - 2026-12-04

First RFCs. There is still no framework code: this release records the design
decisions that the code will follow. RFC 000 to 005 were accepted by the single
maintainer under the founding period rules.

### Added

- The RFC template (`rfcs/TEMPLATE.md`) and a guide to the RFC process and its
  14-day comment period (`rfcs/README.md`), with an index of decided RFCs.
- The `rfc` commit scope in `CONTRIBUTING.md`.
- Temporary founding period rules in `GOVERNANCE.md`, which apply until gate A
  (RFC 000), and the "Accepted (founding period)" RFC status.
- RFC 001, fiber runtime: one loop thread, what blocks and what yields, how
  blocking work is offloaded, and cancellation. A runnable probe is in
  `rfcs/001-fiber-runtime/`.
- RFC 002, schema DSL: one strict, typed definition for params, bodies,
  responses and props, with `422` problem documents.
- RFC 003, scope object: an immutable `Fuchikoma::Scope` for each request, scoped
  repositories, and the explicit, logged `unscoped` escape hatch.
- RFC 004, persistence adapter contract: a fiber-safe pool, a structured query
  tree with the scope rewrite, and a contract for Sequel now and ActiveRecord
  later.
- RFC 005, sidecar mode with a Rails app: reading the Rails session with derived
  keys, a request guard, read-only Rails tables and a health check. A reference
  cookie reader is in `rfcs/005-sidecar-mode/`.

### Notes

- RFC 003, 004 and 005 propose changes to the roadmap (new items in v0.2.3 to
  v0.2.5, and read-only Rails tables moved from v0.5.0 to v0.2.5). The roadmap
  has not been updated yet.
- Every RFC was accepted without waiting for the 14-day comment period, as RFC
  000 allows during the founding period.

## [0.0.2] - 2026-11-25

Supply chain and release automation. There is still no framework code.

### Added

- `DEPENDENCIES.md`, the policy of fewer than 15 runtime gems, each justified.
- Dependabot for Bundler and GitHub Actions, and a `bundler-audit` workflow
  that runs on every pull request, on `main` and every week.
- A tag-triggered release workflow that publishes to RubyGems.org with trusted
  publishing. Running it by hand is a dry run that publishes nothing.
- Release tag checks (`.github/scripts/check-release-tag.sh`): tag name,
  version, changelog section, signature verified by GitHub and tagged commit
  on `main`.
- A reproducible gem build, with build provenance attestations for the gem and
  its SBOM, and a `SHA256SUMS` file.
- A CycloneDX 1.6 SBOM of the gem and its runtime dependencies
  (`.github/scripts/generate-sbom.sh`), attached to every GitHub release.
- Release notes taken from this changelog, and 0.x releases marked as
  pre-releases.
- The release manager rules in `GOVERNANCE.md`: multi-factor authentication
  and signed tags are required.
- `RELEASING.md`, the release runbook.

### Changed

- The repository moved to `KevinSaison/fuchikoma`, and its links were updated.
- The development dependency on minitest moved to 6.1.

## [0.0.1] - 2026-11-24

First release: the repository skeleton. There is no framework code yet.

### Added

- MIT licence, Contributor Covenant 2.1 code of conduct and a security policy
  with a private disclosure address.
- An empty gem (`fuchikoma.gemspec`, `Gemfile`, `Rakefile`, `.ruby-version` and
  `bin/setup`) that exposes `Fuchikoma::VERSION`.
- A GitHub Actions workflow running RuboCop, Steep and the tests on Ruby 3.4
  and 4.0.
- `CONTRIBUTING.md` with the Developer Certificate of Origin sign-off, and a
  pull request check that enforces it.
- `GOVERNANCE.md` describing the steering group, the RFC process and the
  maintainer ladder.
- Issue templates, a pull request template and `CODEOWNERS`.
- A README with the vision, a status banner and the non-goals.

[Unreleased]: https://github.com/KevinSaison/fuchikoma/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/KevinSaison/fuchikoma/compare/v0.0.6...v0.1.0
[0.0.6]: https://github.com/KevinSaison/fuchikoma/compare/v0.0.5...v0.0.6
[0.0.5]: https://github.com/KevinSaison/fuchikoma/compare/v0.0.4...v0.0.5
[0.0.4]: https://github.com/KevinSaison/fuchikoma/compare/v0.0.3...v0.0.4
[0.0.3]: https://github.com/KevinSaison/fuchikoma/compare/v0.0.2...v0.0.3
[0.0.2]: https://github.com/KevinSaison/fuchikoma/compare/v0.0.1...v0.0.2
[0.0.1]: https://github.com/KevinSaison/fuchikoma/releases/tag/v0.0.1
