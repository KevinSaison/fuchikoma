# Architecture decision records

An architecture decision record (ADR) is a short note about one decision: what
was decided, why, and what follows from it. ADRs are for the smaller
architectural decisions that do not need a full
[RFC](../../rfcs/README.md), as [GOVERNANCE.md](../../GOVERNANCE.md) says.

## ADR or RFC?

[GOVERNANCE.md](../../GOVERNANCE.md#substantial-changes-rfcs) lists what needs
an RFC: among others, a new public concept, a breaking change to the API, a new
runtime dependency and a change to the supported Ruby versions. An ADR never
replaces an RFC. It may record how a decision is applied, or a rule that was
agreed elsewhere and is easier to find here. If you are unsure, open an issue
and ask.

## Writing an ADR

1. Copy [`TEMPLATE.md`](TEMPLATE.md) to `docs/adr/NNN-short-title.md`, where
   `NNN` is the next free three-digit number. ADRs and RFCs are numbered
   separately.
2. Keep it to about a page. Link to the sources of any fact that can change.
3. Open a pull request. An ADR is decided like any other change, by
   [lazy consensus](../../GOVERNANCE.md#everyday-changes-lazy-consensus), and
   during the [founding period](../../GOVERNANCE.md#founding-period) by the
   founding maintainer. It has no comment period of its own.

An accepted ADR is not rewritten when the decision changes. A new ADR replaces
it, and the old one is marked "Superseded by ADR NNN". Fixing a typo, a link or
a table of current facts is not a change of decision.

## Index

| ADR | Title | Status | Date |
|-----|-------|--------|------|
| [001](001-ruby-version-policy.md) | Ruby version policy | Accepted | 2026-12-17 |
| [002](002-http1-parsing-and-limits.md) | HTTP/1.1 parsing and default limits | Accepted | 2026-12-27 |
| [003](003-keep-alive.md) | HTTP/1.1 persistent connections | Accepted | 2026-12-27 |
| [004](004-graceful-shutdown.md) | Graceful shutdown | Accepted | 2026-12-28 |
| [005](005-rack-adapter.md) | The Rack 3 adapter | Proposed | 2026-12-28 |
| [006](006-deterministic-test-scheduler.md) | The deterministic scheduler for tests | Proposed | 2026-12-28 |
