# Requests for Comments

A substantial change to Fuchikoma is proposed, discussed and decided in public
through an RFC (Request for Comments) before it is implemented.

[GOVERNANCE.md](../GOVERNANCE.md#the-rfc-process) defines which changes need an
RFC, how the process works and who decides. This page explains how to apply
those rules. If the two ever differ, `GOVERNANCE.md` prevails.

## Writing an RFC

1. Copy [`TEMPLATE.md`](TEMPLATE.md) to `rfcs/NNN-short-title.md`, where `NNN`
   is the next free three-digit number, for example
   `rfcs/001-fiber-runtime.md`. Numbers used by open pull requests are taken.
2. Fill in every section. Write "None" where a section does not apply, so that
   readers know it was considered.
3. Open one pull request per RFC, with a commit such as
   `docs(rfc): RFC 001 fiber runtime and what blocks or yields`, signed off as
   described in [CONTRIBUTING.md](../CONTRIBUTING.md#developer-certificate-of-origin).

## The 14-day comment period

**An RFC pull request stays open for comments for at least 14 calendar days.**

- Open the pull request when the text is ready for comments, not as a GitHub
  draft. The comment period starts that day.
- Write the opening date and the earliest decision date (opening date plus 14
  days) in the header of the RFC and in the pull request description.
- If the proposal changes in a significant way, the period restarts. The author
  says so in a comment and updates both dates. Fixing a typo or clarifying a
  sentence is not a significant change.
- The author answers the comments and updates the text. Objections that remain
  unresolved are summarised in the RFC.
- No RFC is decided before the earliest decision date, even if everyone agrees
  sooner.

## Decision

After the comment period, a maintainer proposes to accept, reject or postpone
the RFC, and it is decided as described in
[GOVERNANCE.md](../GOVERNANCE.md#the-rfc-process). Until gate A, the
[founding period](../GOVERNANCE.md#founding-period) rules say who decides. The
votes and the reasons are public. The author records them in the "Decision"
section, sets the final status and adds the RFC to the index below. The pull
request is then merged, whatever the outcome.

| Status | Meaning |
|--------|---------|
| Proposed | The pull request is open for comments |
| Accepted | The proposal is adopted and can be implemented |
| Accepted (founding period) | Adopted during the founding period and can be implemented; the first steering group confirms or reopens it |
| Rejected | The proposal is not adopted, for the stated reasons |
| Postponed | The proposal may be reconsidered later |
| Withdrawn | The author has dropped the proposal |

Commits that implement an accepted RFC link to it. Changing an accepted decision
needs a new RFC.

## Index

| RFC | Title | Status | Decided on |
|-----|-------|--------|------------|
| [000](000-founding-period.md) | Founding period with a single maintainer | Accepted | 2026-12-04 |
| [001](001-fiber-runtime.md) | Fiber runtime and what blocks or yields | Accepted (founding period) | 2026-12-04 |
| [002](002-schema-dsl.md) | Schema DSL for params, bodies, responses and props | Accepted (founding period) | 2026-12-04 |
| [003](003-scope-object.md) | Scope object and the explicit unscoped escape hatch | Accepted (founding period) | 2026-12-04 |
| [004](004-persistence-adapter.md) | Persistence adapter contract | Accepted (founding period) | 2026-12-04 |
| [005](005-sidecar-mode.md) | Sidecar mode with a Rails app | Accepted (founding period) | 2026-12-04 |
| [006](006-phase-1-before-gate-a.md) | Phase 1 starts while gate A is open | Proposed | |
| [007](007-http2.md) | HTTP/2 on the http-2 gem | Proposed | |
