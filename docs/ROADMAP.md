# Fuchikoma roadmap: v0.0.1 to v1.0.0

Every release from the first commit to 1.0.0, with its goal, its tasks and the
commits that deliver them, so a contributor can pick the next unchecked box and
start. It implements the requirements F1 to F31 of the project's requirements
document and its four phase gates.

A checked box means the commit is merged to `main` with its tests and docs.

## Status

- **Delivered:** v0.0.1 to v0.0.5, and v0.1.0.
- **Gate A is open.** It requires three maintainers from at least two employers
  and a fiscal host, published. Today there is one maintainer and no fiscal
  host. Nothing in this document says otherwise. Until the gate is passed, the
  founding period rules of [RFC 000](../rfcs/000-founding-period.md) apply and
  the phase 1 work below does not start. v0.1.0 did not follow this rule: it
  was built and released before the decision on
  [RFC 006](../rfcs/006-phase-1-before-gate-a.md), which is still open.
- **v0.0.6 is the release that carries the gate A tasks.** Its first commit is
  the publication of this roadmap. The other tasks stay unchecked until they are
  real. The release version number does not mean that the gate is passed.

## Differences from the original plan

This roadmap started as a plan written before the project existed. It differs
from it on these points. None of them went through an RFC, and
[GOVERNANCE.md](../GOVERNANCE.md#the-rfc-process) asks for one for a roadmap
change. The maintainer decided them alone, under the founding period rules, and
they stay open to review.

1. **Project name.** The plan said "Saitama". The name was taken on RubyGems
   and the project is now called Fuchikoma. The trademark and name check is not
   recorded in the repository yet (see v0.0.6).
2. **Monthly contributor call postponed**, with no date. The commit became
   `chore(gov): set up forum and chat`. GitHub Discussions is the forum and
   Zulip the chat.
3. **Commit scopes.** `rfc` and `bench` were added to the scopes of
   `CONTRIBUTING.md`.
4. **RFC 000** (founding period) was added to v0.0.3, with two extra commits.
   RFC 001 to 005 were accepted by the single maintainer without waiting for the
   14-day comment period, as RFC 000 allows.
5. **Changes proposed by RFC 003, 004 and 005 are not applied below yet.** They
   add items to v0.2.3 to v0.2.5 (a boot check, `with_organisation`, the `mode:`
   of `unscoped`, `Scope#to_h` and `load`, three more `fuchikoma check` rules,
   the pool and contract-suite groups, the `fuchikoma-rails` gem), and move
   "safe read-only mode for tables owned by Rails" from v0.5.0 to v0.2.5. The
   module is also named `Fuchikoma::Persistence`, not `Data`. The lists of
   v0.2.x and v0.5.x below are the original ones, and the RFCs prevail where
   they differ.
6. **The benchmark report of v0.0.4 is not published yet.** Its definition of
   done asks for a public report with the hardware stated. The harness and its
   methodology exist.
7. **Grouping of commits.** The original plan listed commits in blocks after the
   release headings. The grouping by release below is a reconstruction in the
   order of the blocks, and may move a commit by one release.
8. **Keep-alive moved from v0.1.1 to v0.1.0**, before graceful shutdown, so
   that the shutdown is written for connections that stay open and the first
   benchmark does not measure a new connection for each request. Chunked and
   streaming responses stay in v0.1.1.

## How to read this roadmap

Each release has a goal, a "done when" test and groups of commits written as
checkboxes in the order they should land.

1. **Versioning.** Semantic Versioning. Before 1.0.0 a minor release (0.N.0)
   adds a capability and may change the API with a changelog note; a patch
   (0.N.P) only fixes. Each release is tagged `vX.Y.Z` and published to
   RubyGems with trusted publishing and MFA.
2. **Commit format.** Conventional Commits: `type(scope): subject`, where type
   is `feat`, `fix`, `perf`, `refactor`, `test`, `docs`, `build`, `ci` or
   `chore`, and scope is one of `runtime`, `router`, `schema`, `data`, `scope`,
   `view`, `front`, `realtime`, `jobs`, `auth`, `ai`, `cli`, `test`, `obs`,
   `deploy`, `i18n`, `gov`, `rfc`, `bench`, `docs` or `ci`.
3. **Commit size.** One logical change, usually under 400 changed lines, with
   its own tests. A commit that needs a design decision links the RFC that
   records it.
4. **Definition of done for a commit.** Tests pass in CI on every supported
   Ruby; public API is typed in RBS and Steep passes; public methods have
   documentation with a runnable example; no new runtime dependency without an
   entry in `DEPENDENCIES.md` explaining why.
5. **Definition of done for a release.** Changelog written, all benchmarks
   re-run and published, security checklist ticked, upgrade notes tested on the
   previous example app, tag pushed, gem published.
6. **Requirement ids.** F1 to F31 refer to the functional requirements of the
   requirements document; a release lists the ones it completes.
7. **Phases and gates.** Versions map to four phases: foundation (v0.0.x),
   walking skeleton (v0.1.x to v0.2.x), public beta (v0.3.x to v0.5.x), release
   1.0 (v0.6.x to v1.0.0). A gate must be passed before the next phase starts.

## Phase 0: v0.0.x Foundation (months 0 to 3)

No framework code yet except the benchmark harness. The aim is to make the
project safe to join and impossible to claim speed without proof. Ends at
gate A: three maintainers and a fiscal host are in place.

### v0.0.1 · Repository skeleton

Done when: an empty gem builds and CI is green on Ruby 3.4 and 4.0.

- [x] `chore(gov): add MIT licence, Contributor Covenant 2.1 and SECURITY.md with a private disclosure address`
- [x] `docs(gov): add CONTRIBUTING.md with Developer Certificate of Origin signoff`
- [x] `docs(gov): add GOVERNANCE.md with steering group, RFC process and maintainer ladder`
- [x] `build: add gemspec, Gemfile, Rakefile, .ruby-version and bin/setup`
- [x] `ci: add GitHub Actions matrix for Ruby 3.4 and 4.0 running RuboCop, Steep and tests`
- [x] `ci(gov): enforce DCO sign-off on pull requests`
- [x] `chore: add issue templates, pull request template and CODEOWNERS`
- [x] `docs: add README with vision, status banner and non-goals`

### v0.0.2 · Supply chain and release automation

Done when: a dry-run release produces a signed gem and an SBOM without manual
steps.

- [x] `ci(release): add tag-triggered release workflow using RubyGems trusted publishing`
- [x] `build: generate a CycloneDX SBOM during release and attach it to the GitHub release`
- [x] `docs: add DEPENDENCIES.md stating the policy of fewer than 15 runtime gems, each justified`
- [x] `ci: add Dependabot and bundler-audit jobs`
- [x] `chore(gov): require MFA and signed tags for every release manager`
- [x] `docs: write the release runbook`

### v0.0.3 · First RFCs

Done when: RFC 001 to 003 are accepted after a 14-day public comment period.
(Delivered under the founding period rules, without the comment period: see
[RFC 000](../rfcs/000-founding-period.md).)

- [x] `docs(gov): add RFC template and 14-day comment period rule`
- [x] `docs(rfc): RFC 000 founding period with a single maintainer` (added)
- [x] `docs(gov): add founding period rules` (added)
- [x] `docs(rfc): RFC 001 fiber runtime and what blocks or yields`
- [x] `docs(rfc): RFC 002 schema DSL for params, bodies, responses and props`
- [x] `docs(rfc): RFC 003 scope object and the explicit unscoped escape hatch`
- [x] `docs(rfc): RFC 004 persistence adapter contract`
- [x] `docs(rfc): RFC 005 sidecar mode with a Rails app`

### v0.0.4 · Benchmark harness

Done when: a public report compares Rails, Rage, Roda and Hanami on four
scenarios with methodology and hardware stated. (The harness and the
methodology are delivered. The public report is not.)

- [x] `feat(bench): add harness with scenarios hello world, JSON response, 200 ms slow upstream and 10,000 routes`
- [x] `feat(bench): add reference apps for Rails API, Rage, Roda and Hanami`
- [x] `build(bench): add load-generator scripts and a Docker Compose environment`
- [x] `ci(bench): run nightly and store results as JSON`
- [x] `feat(bench): render results as a static HTML page`
- [x] `docs(bench): document methodology, warm-up rules and how to reproduce`
- [ ] Publish the first report, made on a machine whose hardware is stated

### v0.0.5 · Contributor experience

Done when: a new contributor runs the test suite in under 10 minutes from a
fresh clone. (Shown by CI only. Nobody new to the project has timed it yet.)

- [x] `build: add devcontainer and Docker development image`
- [x] `docs: add architecture decision records folder with ADR 001 for the Ruby version policy`
- [x] `chore(gov): set up forum and chat` (the monthly contributor call is postponed)
- [x] `docs: add good-first-issue label guide`

### v0.0.6 · Gate A

Done when: three maintainers from at least two employers and a fiscal host are
published.

**This gate is open.** The first commit is the only one that does not depend on
other people.

- [x] `docs: publish the roadmap and the first public announcement`
- [ ] `chore: record the name check on RubyGems, domain registries and trademark databases`
- [ ] `docs(gov): publish steering group and maintainer list`
- [ ] `chore(gov): sign fiscal host agreement and publish the budget page`
- [ ] `docs(gov): publish trademark and name usage policy`

## Phase 1a: v0.1.x Walking skeleton (months 3 to 5)

A thin vertical slice: a fiber server, a router, schemas and a CLI that together
serve a validated JSON endpoint. Requirements touched: F1, F2, F3, F4, F21,
F24. Does not start before gate A.

### v0.1.0 · Fiber core

Done when: a hello-world app answers requests, one process holds 10,000 idle
connections and the Rack 3 core test suite passes.

- [x] `feat(runtime): add Fuchikoma::Application with typed config object`
- [x] `feat(runtime): add scheduler adapter interface with an io-event backed default`
- [x] `feat(runtime): run each connection and request in its own fiber`
- [x] `feat(runtime): add HTTP/1.1 request parser and response writer with size and time limits`
- [x] `feat(runtime): add keep-alive connections`
- [x] `feat(runtime): add graceful shutdown, signal handling and drain timeout`
- [x] `feat(runtime): add Rack 3 adapter`
- [x] `test(runtime): add deterministic scheduler helper for tests`
- [x] `test(bench): add Fuchikoma to the hello-world scenario of the harness`

### v0.1.1 · Protocols

Done when: curl and a browser can use HTTP/1.1 and HTTP/2 over TLS, and
streaming responses work.

- [ ] `feat(runtime): add HTTP/2 support with stream multiplexing`
- [ ] `feat(runtime): add TLS termination with certificate reload`
- [ ] `feat(runtime): add chunked and streaming responses`
- [ ] `feat(runtime): add request limits for headers, body size and idle time`
- [ ] `feat(runtime): add PROXY protocol and trusted-proxy handling`
- [ ] `test(runtime): add protocol conformance tests`

### v0.1.2 · Router

Done when: route lookup time is flat from 10 to 10,000 routes in the r10k
method.

- [ ] `feat(router): add routing DSL with verbs, paths and named routes`
- [ ] `feat(router): compile routes into a radix tree at boot`
- [ ] `feat(router): add resources, nesting, scopes and constraints`
- [ ] `feat(router): add path and URL helpers generated from route names`
- [ ] `feat(router): add 404 and 405 handling with Allow header`
- [ ] `feat(router): mount Rack apps at a path`
- [ ] `perf(router): add 10,000-route benchmark scenario and fix the slowest paths`

### v0.1.3 · Schemas, part 1: input

Done when: a bad payload returns a structured 422 with field paths and
messages. Design: [RFC 002](../rfcs/002-schema-dsl.md).

- [ ] `feat(schema): add type system for string, integer, float, boolean, time, enum, array and hash`
- [ ] `feat(schema): add coercion rules and constraints such as min, max, format and presence`
- [ ] `feat(schema): add nested schemas and optional or nullable fields`
- [ ] `feat(schema): add JSON body and query parsing into schema input`
- [ ] `feat(schema): add error object with field paths and stable error codes`
- [ ] `test(schema): add property-based tests for coercion`

### v0.1.4 · Schemas, part 2: output and OpenAPI

Done when: the generated OpenAPI file validates against the official 3.1
schema.

- [ ] `feat(schema): add response schemas and serialization`
- [ ] `feat(schema): generate OpenAPI 3.1 components from schemas`
- [ ] `feat(router): generate OpenAPI paths and operations from routes`
- [ ] `feat(cli): add fuchikoma openapi command`
- [ ] `test(schema): validate generated OpenAPI against the official JSON schema`

### v0.1.5 · Actions and middleware

Done when: a JSON endpoint declares input and output schemas and returns correct
errors for all failure cases.

- [ ] `feat(runtime): add Fuchikoma::Action base class with input and output schema declarations`
- [ ] `feat(runtime): add middleware stack and per-route middleware`
- [ ] `feat(runtime): add content negotiation for JSON and HTML`
- [ ] `feat(runtime): add cookies, headers and redirect helpers`
- [ ] `feat(runtime): add centralised error handling with problem-details responses`
- [ ] `feat(runtime): add secure default headers: CSP, HSTS, X-Content-Type-Options and cookie flags`

### v0.1.6 · CLI and configuration

Done when: `fuchikoma new demo && cd demo && fuchikoma server` serves a page in
under one minute.

- [ ] `feat(cli): add fuchikoma new with the application skeleton`
- [ ] `feat(cli): add server, console, routes and version commands with --help and JSON output`
- [ ] `feat(runtime): add layered configuration from defaults, files, environment and secrets`
- [ ] `feat(runtime): validate configuration at boot and list every invalid setting`
- [ ] `feat(runtime): add code reloading with Zeitwerk and a 100 ms reload budget`
- [ ] `docs: add getting started guide for the walking skeleton`

### v0.1.7 · Load-test milestone

Done when: the F1 test passes: 10,000 concurrent requests with a 200 ms upstream
on one process, memory under 1 GB, p95 latency under 400 ms.

- [ ] `test(bench): add the F1 load-test scenario`
- [ ] `perf(runtime): fix the top three bottlenecks found by profiling`
- [ ] `perf(runtime): cut idle memory per connection`
- [ ] `docs(bench): publish the first Fuchikoma results beside Rails, Rage, Roda and Hanami`

## Phase 1b: v0.2.x Data, scopes and the sidecar demo (months 5 to 6)

The skeleton gets a database, the scope object, typing and its first real-world
use beside Rails. Requirements touched: F5, F6, F7, F8, F22, F31 (first part).
Ends at gate B. See difference 5 above: RFC 003, 004 and 005 add to this phase.

### v0.2.0 · Persistence adapter and Sequel

Done when: the adapter contract suite passes on Sequel with PostgreSQL and
SQLite. Design: [RFC 004](../rfcs/004-persistence-adapter.md).

- [ ] `feat(data): define the persistence adapter contract for queries, transactions and migrations`
- [ ] `test(data): add adapter contract test suite`
- [ ] `feat(data): add Sequel adapter for PostgreSQL and SQLite`
- [ ] `feat(data): add fiber-safe connection pool sized from configuration`
- [ ] `feat(data): add transaction helper with an after-commit hook`
- [ ] `test(data): add 1,000-fiber concurrency test showing no leaked connections or deadlocks`

### v0.2.1 · Migrations and database commands

Done when: a fresh app creates, migrates, seeds and rolls back a database from
the CLI.

- [ ] `feat(data): add migration DSL and version table`
- [ ] `feat(cli): add db create, migrate, rollback, seed and reset commands`
- [ ] `feat(data): add schema dump and load`
- [ ] `feat(data): add seeds loader and test database setup`
- [ ] `docs: add data guide`

### v0.2.2 · Repositories and records

Done when: a CRUD example uses one schema for the table, the form input and the
JSON output.

- [ ] `feat(data): add repository base class with find, where, create, update and delete`
- [ ] `feat(data): map records to plain Ruby structs`
- [ ] `feat(data): add associations and eager loading`
- [ ] `feat(schema): derive input and output schemas from a table definition`
- [ ] `feat(cli): add generate resource producing migration, repository, schema, action and tests`

### v0.2.3 · Scope object

Done when: a query run without a scope fails in a generated app, in both a
static check and a runtime test. Design: [RFC 003](../rfcs/003-scope-object.md).

- [ ] `feat(scope): add Fuchikoma::Scope holding user, organisation, request id and permissions`
- [ ] `feat(router): create the scope at the start of every request`
- [ ] `feat(scope): pass the scope to actions and repositories as an explicit argument`
- [ ] `feat(data): add scope-aware repositories that add tenant and owner conditions automatically`
- [ ] `feat(scope): add unscoped(reason:) and log every use`
- [ ] `feat(cli): add fuchikoma check rule that flags unscoped queries`
- [ ] `docs: add scope guide with the tenant-isolation example`

### v0.2.4 · Typing and test helpers

Done when: a fresh app passes `steep check` in strict mode, and tests run with a
fixed seed including concurrency tests.

- [ ] `feat(schema): emit RBS signatures from schemas`
- [ ] `feat(schema): emit inline RBS comments for generated code`
- [ ] `feat(cli): add fuchikoma check command running Steep and the scope rule`
- [ ] `build: ship a Steepfile and an optional Sorbet RBI export`
- [ ] `feat(test): add request test helpers`
- [ ] `feat(test): add RSpec and Minitest adapters`
- [ ] `feat(test): add fixtures built from schemas`

### v0.2.5 · Sidecar demo

Done when: a sample Rails 8 app delegates one endpoint to a Fuchikoma service,
and a user signed in to Rails is authenticated there with the same scope and no
second login. Design: [RFC 005](../rfcs/005-sidecar-mode.md).

- [ ] `feat(scope): verify and decrypt Rails session cookies with a shared secret`
- [ ] `feat(data): connect to an existing Rails database with a read and write adapter`
- [ ] `build: add the fuchikoma-rails gem providing the shared scope and a health check`
- [ ] `docs(examples): add examples/rails-sidecar with path-based routing through a reverse proxy`
- [ ] `test(examples): add an end-to-end test for the shared login`
- [ ] `docs: write RFC 005 follow-up with what the demo taught`

### v0.2.6 · Gate B

Done when: the F1 load test is green in CI and the benchmark report is public.

- [ ] `ci(bench): make the F1 load test a required check on main`
- [ ] `docs(bench): publish the v0.2 benchmark report with raw data`
- [ ] `docs: publish the migration guide for Rails developers, draft`
- [ ] `chore(gov): review issue backlog and publish the beta plan`

## Phase 2a: v0.3.x Views, front-end and real-time (months 6 to 8)

The framework starts to render pages and push updates. Requirements touched: F9,
F11, F12, F13, F29. Phase 2 as a whole is the public beta and ends at gate C.

### v0.3.0 · Templates

Done when: a page renders from a layout and partials with all output escaped by
default.

- [ ] `feat(view): add ERB template engine with automatic HTML escaping`
- [ ] `feat(view): add layouts, partials and render helpers`
- [ ] `feat(view): add explicit raw marker for unsafe HTML and a lint rule against its overuse`
- [ ] `feat(view): add template caching with reload in development`
- [ ] `test(view): add escaping test suite covering attributes, scripts and URLs`

### v0.3.1 · Components

Done when: a component declares typed props with a schema and a wrong prop
raises a clear error in development.

- [ ] `feat(view): add Ruby component DSL with slots`
- [ ] `feat(view): validate component props against schemas`
- [ ] `feat(view): generate RBS for component props`
- [ ] `feat(cli): add generate component`
- [ ] `docs: add component guide`

### v0.3.2 · Assets

Done when: `fuchikoma new` produces one Tailwind build process, never two.

- [ ] `feat(front): add Vite integration with manifest-based fingerprinting`
- [ ] `feat(front): add a no-Node option with fingerprinted static assets`
- [ ] `feat(front): add single CSS pipeline and Tailwind option`
- [ ] `feat(cli): add dev command starting server and asset watcher together`
- [ ] `test(front): add generator test asserting a single CSS build process`

### v0.3.3 · HTML over the wire

Done when: Turbo Drive and Turbo Streams work unmodified against a Fuchikoma
app.

- [ ] `feat(front): add frame-aware responses and partial rendering`
- [ ] `feat(front): add stream actions rendered from templates and components`
- [ ] `feat(front): add form helpers with CSRF protection`
- [ ] `test(front): add browser tests against Turbo Drive and Turbo Streams`
- [ ] `docs: add HTML-over-the-wire guide`

### v0.3.4 · WebSockets and server-sent events

Done when: one core broadcasts to 5,000 subscribers in under 500 ms.

- [ ] `feat(realtime): add WebSocket upgrade and framing on the fiber runtime`
- [ ] `feat(realtime): add server-sent events`
- [ ] `feat(realtime): add channels with scope-based authorisation`
- [ ] `feat(realtime): add in-process pub/sub and presence`
- [ ] `feat(realtime): add back-pressure and slow-consumer disconnects`
- [ ] `test(bench): add the 5,000-subscriber broadcast scenario`

### v0.3.5 · Sessions, forms and languages

Done when: the same page renders in English, French and Arabic from message
catalogues, with right-to-left layout.

- [ ] `feat(runtime): add encrypted cookie sessions and flash messages`
- [ ] `feat(view): add form builder driven by schemas`
- [ ] `feat(i18n): add locale resolution, message catalogues and pluralisation`
- [ ] `feat(i18n): add right-to-left support in generated layouts`
- [ ] `docs: add i18n guide in English and French`

### v0.3.6 · Example app and accessibility

Done when: the Bookshelf example app passes WCAG 2.2 AA checks on generated
forms and layouts.

- [ ] `docs(examples): add Bookshelf app with views, forms, WebSockets and a database`
- [ ] `test(front): add automated accessibility checks to generator tests`
- [ ] `fix(view): correct the issues found by the accessibility audit`
- [ ] `docs: add accessibility guide`

## Phase 2b: v0.4.x Jobs, authentication, observability and testing (months 8 to 10)

The single-process promise becomes real: background work, login, traces and a
full test toolkit. Requirements touched: F14, F16, F17, F22, F23.

### v0.4.0 · Durable jobs

Done when: a job enqueued in a transaction runs only after the commit and
survives a process restart.

- [ ] `feat(jobs): add job base class with typed arguments from schemas`
- [ ] `feat(jobs): add database-backed queue table and migrations`
- [ ] `feat(jobs): run workers as fibers inside the application process`
- [ ] `feat(jobs): enqueue after commit through the transaction hook`
- [ ] `feat(jobs): add delayed and scheduled execution`
- [ ] `feat(scope): carry the scope and request id into every job`

### v0.4.1 · Job reliability

Done when: a 100,000-job drain test loses no job, including when the process is
killed twice in the middle.

- [ ] `feat(jobs): add retries with backoff and a dead-letter state`
- [ ] `feat(jobs): add recurring jobs from a schedule file`
- [ ] `feat(jobs): add continuations so long jobs resume from the last completed step`
- [ ] `feat(jobs): add crash recovery with visibility timeouts`
- [ ] `feat(cli): add jobs list, retry and purge commands`
- [ ] `test(jobs): add the 100,000-job drain and kill test`

### v0.4.2 · Authentication, part 1

Done when: a generated app has working sign-up, sign-in and sign-out with rate
limiting.

- [ ] `feat(auth): add password hashing with Argon2 and a breach check using k-anonymity`
- [ ] `feat(auth): add session management with rotation and revocation`
- [ ] `feat(auth): add rate limiting and lockout for sign-in attempts`
- [ ] `feat(cli): add generate authentication`
- [ ] `test(auth): add tests for session fixation and brute-force protection`

### v0.4.3 · Authentication, part 2

Done when: generated flows pass an OWASP ASVS level 2 checklist.

- [ ] `feat(auth): add magic-link sign-in`
- [ ] `feat(auth): add passkeys with WebAuthn`
- [ ] `feat(auth): add sudo mode for sensitive actions`
- [ ] `feat(auth): add account recovery and email change flows`
- [ ] `docs: publish the ASVS level 2 checklist with a status for every item`

### v0.4.4 · Authorisation

Done when: a route without a policy answers 403 in production mode.

- [ ] `feat(auth): add policy classes attached to scopes`
- [ ] `feat(auth): deny by default for routes and channels without a policy`
- [ ] `feat(cli): add fuchikoma check rule listing routes without a policy`
- [ ] `docs: add authorisation guide`

### v0.4.5 · Observability

Done when: one trace shows the request, its queries, the job it created and an
outbound call with the same request id.

- [ ] `feat(obs): add structured event bus used by every layer`
- [ ] `feat(obs): add OpenTelemetry tracing and metrics exporters`
- [ ] `feat(obs): add JSON logging with request id and scope fields`
- [ ] `feat(obs): propagate request ids into jobs, channels and outbound HTTP`
- [ ] `feat(runtime): add health, readiness and graceful-shutdown endpoints`
- [ ] `docs: add observability guide with a dashboard example`

### v0.4.6 · Testing toolkit

Done when: the suite runs identically with a fixed seed, and coverage and
mutation gates are enforced in CI.

- [ ] `feat(test): add component, job and WebSocket test helpers`
- [ ] `feat(test): add test client for agents and tools, ready for the AI layer`
- [ ] `ci: enforce 95% line coverage on the core`
- [ ] `ci: add mutation testing for router, schema and scope code`
- [ ] `docs: add testing guide`

## Phase 2c: v0.5.x Public beta (months 10 to 12)

What is built is hardened, documented and put in front of real users, first of
all Rails teams. Requirements touched: F25, F28, F31, plus the quality and
security targets. Ends at gate C: month-12 targets met, five Rails teams in
production and no open critical issue.

### v0.5.0 · Sidecar mode complete

Done when: a Rails team can add a Fuchikoma service to an existing app in a day
by following the guide.

- [ ] `feat(scope): add subdomain and path routing modes to the shared scope`
- [ ] `feat(data): add safe read-only mode for tables owned by Rails` (moved to v0.2.5 by RFC 005)
- [ ] `feat(jobs): enqueue from Rails into the Fuchikoma queue and the reverse`
- [ ] `build: publish fuchikoma-rails with Rails 8 and Rails 8.1 support`
- [ ] `docs: add the sidecar adoption guide with three worked examples`

### v0.5.1 · Rack compatibility

Done when: ten popular Rack middleware gems pass a smoke test inside a
Fuchikoma app.

- [ ] `feat(runtime): add the Rack 3 compatibility layer for middleware`
- [ ] `feat(router): mount mountable Rack apps with path and host rules`
- [ ] `test(runtime): add the compatibility matrix with ten middleware gems`
- [ ] `docs: publish the compatibility matrix`

### v0.5.2 · Slices and boundaries

Done when: access to a constant outside a slice's declared interface fails
`fuchikoma check`.

- [ ] `feat(runtime): add slices with a declared public interface`
- [ ] `feat(runtime): check slice boundaries at boot`
- [ ] `feat(cli): add generate slice`
- [ ] `docs(rfc): RFC 006 slice layout prepared for Ruby::Box isolation`

### v0.5.3 · Documentation

Done when: a developer new to Fuchikoma reaches a working page in under 10
minutes using only the guides.

- [ ] `docs: write the getting started guide and the tutorial application`
- [ ] `docs: generate the API reference with a runnable example on every public method`
- [ ] `docs: write Fuchikoma for Rails developers with a concept map`
- [ ] `docs: translate the main guides into French`
- [ ] `docs: add AGENTS.md and the conventions file to generated apps`
- [ ] `feat(cli): add fuchikoma describe printing routes, schemas and scopes as JSON`

### v0.5.4 · Security review

Done when: an independent review finds no open critical or high issue and the
private disclosure process has been rehearsed.

- [ ] `docs: write the threat model`
- [ ] `test(runtime): add fuzzing for the HTTP parser, router and schema coercion`
- [ ] `ci: add dependency audit and secret scanning as required checks`
- [ ] `fix: address every finding of the review in separate commits referencing the report`
- [ ] `docs: publish the security review summary`
- [ ] `chore(gov): rehearse the CVE and advisory process`

### v0.5.5 · Public beta and gate C

Done when: the month-12 targets in section 11 of the requirements document are
met.

- [ ] `docs: announce the public beta with the migration and sidecar guides`
- [ ] `chore(gov): open the beta programme with a feedback form and a weekly triage`
- [ ] `docs(examples): add example apps: Bookshelf, a SaaS starter and an agent backend`
- [ ] `ci(bench): publish the beta benchmark report`
- [ ] `chore(gov): review gate C with the steering group and record the decision`

## Phase 3: v0.6.x to v0.9.x Road to 1.0 (months 12 to 18)

The differentiating features arrive, then everything is frozen, measured and
polished. Requirements touched: F10, F15 (deferred), F18, F19, F26, F27 and the
performance targets. Each minor below is also a beta-stable release: no API
change without a deprecation.

### v0.6.0 · AI client and agents

Done when: the same agent runs against two model providers by changing one
configuration value.

- [ ] `feat(ai): add provider-agnostic LLM client interface with retries and timeouts`
- [ ] `feat(ai): add provider adapters for three providers behind the same interface`
- [ ] `feat(ai): add streaming responses over server-sent events and WebSockets`
- [ ] `feat(ai): add structured output validated by schemas`
- [ ] `feat(ai): add embeddings and a vector-search helper for PostgreSQL`
- [ ] `feat(ai): add Fuchikoma::Tool with typed inputs from schemas`
- [ ] `feat(ai): add Fuchikoma::Agent loop with tool calling, step limits and cancellation`
- [ ] `feat(obs): add events for tokens, latency and cost per call`

### v0.6.1 · MCP exposure

Done when: an MCP client lists and calls an example tool, authenticated by the
scope, while development reloading still works.

- [ ] `feat(ai): mount an MCP server built on the official MCP Ruby SDK`
- [ ] `feat(ai): expose any route or tool as an MCP tool or resource with its schema`
- [ ] `feat(scope): authenticate MCP requests and carry the scope into tool calls`
- [ ] `feat(runtime): support the streamable HTTP transport on the fiber runtime`
- [ ] `fix(ai): keep code reloading working in development with mounted MCP servers`

### v0.6.2 · Agent testing

Done when: an agent test runs offline and deterministically from recorded model
responses.

- [ ] `docs: add the agents and MCP guide`
- [ ] `feat(test): add record and replay for model responses`
- [ ] `feat(test): add an evaluation harness with datasets and scored assertions`
- [ ] `feat(ai): add prompt files with version identifiers`
- [ ] `feat(cli): add fuchikoma ai eval`
- [ ] `docs: update AGENTS.md template with agent and tool conventions`

### v0.7.0 · Islands

Done when: one generator adds a React island whose props type is generated from
the Ruby schema.

- [ ] `feat(front): add island marker that renders on the server and hydrates on the client`
- [ ] `feat(front): generate TypeScript types from Ruby schemas`
- [ ] `feat(cli): add generate island for React, Vue and Svelte`
- [ ] `feat(front): add optional server-side rendering for islands`
- [ ] `test(front): add browser tests for hydration and prop changes`
- [ ] `docs: add islands guide`

### v0.8.0 · ActiveRecord adapter

Done when: the Bookshelf app passes its whole suite on Sequel and on
ActiveRecord, on PostgreSQL and SQLite.

- [ ] `feat(data): add ActiveRecord adapter implementing the adapter contract`
- [ ] `feat(scope): apply scopes to ActiveRecord relations by default`
- [ ] `feat(data): reuse ActiveRecord migrations and schema files`
- [ ] `test(data): run the contract suite and the example apps on both adapters`
- [ ] `docs: add adapter choice guide`

### v0.8.1 · Upgrade tool

Done when: two consecutive minor releases upgrade a sample app with no manual
edit beyond the generated report.

- [ ] `feat(cli): write generator version headers into generated files`
- [ ] `feat(cli): add fuchikoma upgrade producing a three-way diff and a report`
- [ ] `feat(runtime): add deprecation API carrying a removal version and a replacement`
- [ ] `ci: add upgrade tests between consecutive releases on the example apps`
- [ ] `docs: add the upgrade and deprecation policy`

### v0.8.2 · Deployment

Done when: a zero-downtime deploy to one virtual machine is demonstrated end to
end.

- [ ] `feat(deploy): generate a reproducible Dockerfile`
- [ ] `feat(deploy): generate a Kamal-compatible deployment configuration`
- [ ] `feat(runtime): add rolling restart with connection draining`
- [ ] `docs: add deployment guide for a single virtual machine and for several`
- [ ] `docs(examples): record the demo deploy of the SaaS starter`

### v0.9.0 · Box isolation, opt-in

Done when: two slices can load different versions of one gem in a sample app
with an environment flag, and the app still starts normally without it.

- [ ] `feat(runtime): add experimental per-slice isolation using Ruby::Box`
- [ ] `test(runtime): add the two-versions-of-one-gem example`
- [ ] `docs: document the limits while Ruby::Box is experimental`

### v0.9.1 · Performance pass

Done when: idle memory is under 80 MB, a new app boots in under 1 second and a
one-file reload takes under 100 ms.

- [ ] `perf(runtime): profile boot and remove the slowest requires`
- [ ] `perf(runtime): reduce per-fiber allocations`
- [ ] `perf(router): re-run the 10,000-route benchmark and fix regressions`
- [ ] `perf(view): add template and component compilation caches`
- [ ] `docs(bench): publish the pre-1.0 benchmark report`

### v0.9.2 · API freeze

Done when: every public method is typed, documented with an example and either
stable or marked experimental.

- [ ] `refactor: remove all deprecated APIs scheduled for removal before 1.0`
- [ ] `docs: generate the stable API list and mark experimental parts`
- [ ] `test: complete RBS coverage of the public API and require Steep in CI`
- [ ] `docs: complete the changelog from 0.0.1`

### v0.9.3 and v0.9.4 · Release candidates

Done when: two weeks pass with no new critical issue after each candidate.

- [ ] `chore: tag v0.9.3 as release candidate 1 and ask beta teams to upgrade`
- [ ] `fix: handle every issue labelled rc-blocker`
- [ ] `chore: tag v0.9.4 as release candidate 2`
- [ ] `docs: publish the 1.0 upgrade guide from the last beta`

### v1.0.0 · Release (month 18)

Done when: gate D is passed: every must-have requirement passes its acceptance
test and the public API is frozen under Semantic Versioning.

- [ ] `test: run the full acceptance suite for F1 to F31 marked must-have and attach the results to the release`
- [ ] `docs: finalise the changelog, upgrade guide and security policy`
- [ ] `chore(gov): confirm the steering group, budget and the release calendar for the next two years`
- [ ] `chore: tag v1.0.0, publish the gem with SBOM and signed tag`
- [ ] `docs: publish the 1.0 announcement, the benchmark report and the migration stories of beta teams`
- [ ] `chore(gov): start long-term support: the last minor of 1.x gets 18 months of fixes`

## Requirement to release map

| Requirement | Delivered in |
|-------------|--------------|
| F1 fibers per request, job and socket | v0.1.0, v0.1.7 |
| F2 built-in server, HTTP/2 | v0.1.0, v0.1.1 |
| F3 routing | v0.1.2 |
| F4 schemas and OpenAPI | v0.1.3, v0.1.4 |
| F5 typing with RBS and Steep | v0.2.4 |
| F6, F7 persistence and fiber-safe pool | v0.2.0 to v0.2.2 |
| F8 scope | v0.2.3 |
| F9 views and components | v0.3.0, v0.3.1 |
| F10 islands | v0.7.0 |
| F11 HTML over the wire | v0.3.3 |
| F12 single CSS pipeline | v0.3.2 |
| F13 WebSockets and SSE | v0.3.4 |
| F14 durable jobs | v0.4.0, v0.4.1 |
| F15 external queue adapter | after 1.0 (v1.1) |
| F16 authentication | v0.4.2, v0.4.3 |
| F17 authorisation | v0.4.4 |
| F18 agents and tools | v0.6.0 |
| F19 MCP exposure | v0.6.1 |
| F20 AGENTS.md and describe | v0.5.3 |
| F21 CLI | v0.1.6 and every later minor |
| F22 testing | v0.2.4, v0.4.6 |
| F23 observability | v0.4.5 |
| F24 configuration | v0.1.6 |
| F25 slices | v0.5.2, v0.9.0 |
| F26 upgrade tool | v0.8.1 |
| F27 deployment | v0.8.2 |
| F28 Rack compatibility | v0.5.1 |
| F29 internationalisation | v0.3.5 |
| F30 admin generator | after 1.0 (v1.2) |
| F31 sidecar mode | v0.2.5, v0.5.0 |

## After 1.0

The cadence is two minor releases a year and at most one major. Candidates, in
the order the community should vote on them:

1. **v1.1.0** External job queue adapter (F15) for Redis-class scale-out,
   external pub/sub adapter, read replicas.
2. **v1.2.0** Admin generator from schemas (F30) and a plugin directory with a
   compatibility badge.
3. **v1.3.0** Ruby::Box isolation promoted from opt-in to supported, when Ruby
   core lifts its experimental status.
4. **v2.0.0** Only if a breaking change is justified by an accepted RFC;
   otherwise the project stays on 1.x.
