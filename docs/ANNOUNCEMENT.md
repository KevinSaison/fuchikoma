# Fuchikoma: where the project stands, and what it needs

Fuchikoma is a proposed Ruby web framework: fiber-native, typed, one process,
with secure-by-default data access and first-class support for AI agents. It is
built in public, under the MIT licence, by one maintainer.

This page says what exists today, what does not, and what help would change the
most. It is not a release announcement. Each version has its own write-up on the
[blog](https://kevinsaison.wordpress.com).

> **Note of 2026-12-30.** This page was written before 0.1.0, which was
> released although gate A is open. See
> [RFC 006](../rfcs/006-phase-1-before-gate-a.md), still open for comment. The
> text below was not rewritten.

## What exists

- **No framework code.** The gem is empty and exposes `Fuchikoma::VERSION`. It
  does nothing, and you should not depend on it.
- **A release process you can check.** Signed tags, a reproducible build, an
  SBOM, build provenance attestations and RubyGems trusted publishing, with no
  API key anywhere. See [RELEASING.md](../RELEASING.md).
- **Six design documents** (RFC 000 to 005): the fiber runtime and what blocks
  or yields, the schema DSL, the scope object, the persistence contract, and
  sidecar mode beside a Rails app. See [`rfcs/`](../rfcs/).
- **A benchmark harness and its written method**, with reference applications
  for Rails, Rage, Roda and Hanami. It is built before the framework so that any
  later speed claim can be reproduced. See [`bench/`](../bench/). The harness has
  produced no published report yet, so nothing here says that one framework is
  faster than another.
- **Governance written down** before the first line of framework code:
  [GOVERNANCE.md](../GOVERNANCE.md), a Code of Conduct and a security policy.
- **A [roadmap](ROADMAP.md)** from v0.0.1 to v1.0.0, release by release.

## What does not exist

- A framework. The first runtime code is v0.1.0, and it does not start before
  gate A (below).
- Any performance number for Fuchikoma.
- A steering group, a fiscal host, a trademark policy or a recorded name check.
  The name "Fuchikoma" is a working name and may change before 1.0.
- Public review of the six RFCs before they were decided. The maintainer
  accepted them alone, the same day, under the founding period rules of
  [RFC 000](../rfcs/000-founding-period.md). The 14-day comment period that
  [GOVERNANCE.md](../GOVERNANCE.md) asks for did not happen. The review is open
  now, and the first steering group can reopen any of them.

## Where the project stands

Phase 0 is nearly done, and it ends at **gate A**: three maintainers from at
least two employers, and a fiscal host, published. **Gate A is open.** Today
there is one maintainer and no host. The roadmap does not move on to the
framework until the gate is passed, and the project cuts scope rather than lower
the gate.

The project was written with the help of Claude, and the commits carry its
co-author line. The decisions, and the mistakes, are the maintainer's.

## What would help most

1. **Maintainers.** Gate A needs two more people, from at least one other
   employer, who are willing to share the review and release work. The ladder is
   in [GOVERNANCE.md](../GOVERNANCE.md#maintainer-ladder). Open a discussion if
   you are interested, or want to ask what it involves.
2. **A fiscal host.** If you know a non-profit host or fiscal sponsor that
   accepts an open source Ruby project, or have been through the process, tell
   us what to expect.
3. **Reviewers for the RFCs.** Read one, and tell us what is wrong in it. RFC
   001, 003 and 004 are the ones where an outside opinion helps most.
4. **Reviewers for the benchmark applications.** Read the application of a
   framework you know, and say where it is unfair to it. See
   [`bench/METHODOLOGY.md`](../bench/METHODOLOGY.md).
5. **People who try the setup.** Follow [CONTRIBUTING.md](../CONTRIBUTING.md),
   time it, and report how long it took. The "under 10 minutes" target is shown
   only by CI, not yet by a newcomer.

## How to take part

- Questions and early ideas: GitHub Discussions on the
  [repository](https://github.com/KevinSaison/fuchikoma/discussions).
- Tasks for newcomers: issues labelled
  [`good first issue`](https://github.com/KevinSaison/fuchikoma/labels/good%20first%20issue).
- Commits need a `Signed-off-by` line (`git commit -s`): see
  [CONTRIBUTING.md](../CONTRIBUTING.md).
- Security reports go through [SECURITY.md](../SECURITY.md), never a public
  issue.
