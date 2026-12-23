# RFC 000: Founding period with a single maintainer

| Field | Value |
|-------|-------|
| Status | Accepted |
| Author | Kevin Saison (KevinSaison) |
| Pull request | None (single maintainer, see RFC 000) |
| Roadmap release | v0.0.3 |
| Comment period opened | 2026-11-29 |
| Earliest decision date | 2026-12-13 (opening date plus 14 days) |

## Summary

Fuchikoma has a single maintainer, so it cannot yet form the steering group that
accepts RFCs, nor review its maintainer's changes. This RFC defines a temporary
founding period, ending at gate A, during which the founding maintainer decides
RFCs and may merge his own pull requests. The 14-day public comment period stays
mandatory, and the first steering group reviews what was accepted.

## Motivation

`GOVERNANCE.md` describes a project with several maintainers:

- an RFC is accepted by a majority of a steering group of three to five
  maintainers;
- a change is merged once a committer other than its author approves it;
- the security disclosure address is monitored by at least two maintainers.

None of this is possible today. Gate A, which requires three maintainers from at
least two employers and a fiscal host, is planned for v0.0.6, while v0.0.3 needs
RFC 001 to 003 to be accepted. Without explicit rules, either the project stops
or its written rules are silently ignored.

### Non-goals

- Changing how decisions are made once gate A is passed.
- Shortening or removing the public comment period.
- Changing the requirements of gate A, the maintainer ladder or the release
  manager rules.

## Proposal

### Founding period rules

The founding maintainer is Kevin Saison.

1. **Duration.** The founding period starts when this RFC is accepted and ends
   automatically when gate A is passed. If another maintainer is appointed
   before then, rules 2 and 4 stop applying: RFCs are decided by a majority of
   the maintainers, a tie meaning the proposal is not adopted, and authors again
   need an approving review. The other rules apply until gate A.
2. **Decision.** The founding maintainer exercises the powers of the steering
   group to decide RFCs, including on blocking objections. No separate voting
   period follows the comment period. This rule grants no other power of the
   steering group.
3. **Transparency.** The comment period still lasts at least 14 calendar days.
   Each RFC is announced publicly when its pull request opens. Every comment is
   answered in public before the decision. The "Decision" section gives the
   reasons, lists the unresolved objections, says so if nobody else commented
   and declares any personal or employer interest. Having written an RFC does
   not prevent the founding maintainer from deciding it.
4. **Merging.** The founding maintainer may merge his own pull request without
   an approving review once every check passes. Changes still go through a pull
   request, and open review comments are answered before merging. RFC pull
   requests also wait for their decision.
5. **Review.** Any other RFC accepted during the founding period has the status
   "Accepted (founding period)" and can be implemented like any accepted RFC.
   Within 30 days of its formation, the first steering group confirms or reopens
   each of these RFCs. One that is not reopened in that time is confirmed.
   Reopening takes a new RFC, and the original remains in force until the new one
   is decided.
6. **Limits.** These rules cannot be used to change the rules on assets, money
   and neutrality, the removal rules, or the composition and voting rules of the
   steering group that apply after the founding period. Such changes wait for the
   steering group.
7. **Security reports.** The founding maintainer alone monitors the private
   disclosure address. The targets of `SECURITY.md` are unchanged.

### Roadmap change for v0.0.3

The release is done when:

> RFC 000 to 003 are accepted by the founding maintainer after a 14-day public
> comment period, with every comment answered. The first steering group confirms
> or reopens them after gate A.

Its commits become:

1. `docs(gov): add RFC template and 14-day comment period rule`
2. `docs(rfc): RFC 000 founding period with a single maintainer` (new)
3. `docs(gov): add founding period rules` (new)
4. `docs(rfc): RFC 001 fiber runtime and what blocks or yields`
5. `docs(rfc): RFC 002 schema DSL for params, bodies, responses and props`
6. `docs(rfc): RFC 003 scope object and the explicit unscoped escape hatch`
7. `docs(rfc): RFC 004 persistence adapter contract`
8. `docs(rfc): RFC 005 sidecar mode with a Rails app`
9. `chore: release v0.0.3` (new)

RFC 004 and 005 are part of the release, but their acceptance is not part of the
definition above.

### Bootstrap

This RFC changes who decides, and no steering group exists to approve it.
`GOVERNANCE.md` says that the founding maintainers form the first steering group,
and asks for a two-thirds majority of that group to change voting rules. There is
one founding maintainer, short of the three members required, so he accepts this
RFC alone, after the full comment period. This is stated openly rather than
presented as a steering group decision.

[The pull request that added the RFC
template](https://github.com/KevinSaison/fuchikoma/pull/9) was merged without a
second approval before this RFC existed. Accepting this RFC ratifies that merge.
Until the decision, the pull request carrying this RFC stays open like any other.

### Public interface

No change to the code or to the gem's API. If the RFC is accepted:

- `GOVERNANCE.md` gains a "Founding period" section with the rules above, marked
  as a temporary exception to the "No single point of control" principle;
- `rfcs/README.md` lists the status "Accepted (founding period)".

### Behaviour and errors

- If gate A slips, the founding period continues. See "Open questions".
- If a comment leads to a significant change, the comment period restarts, which
  also delays any decision that depends on these rules.
- No other RFC is decided under these rules before this one is accepted. If it
  is rejected, no RFC can be decided until another solution is adopted.

## Impact

### Concurrency

None.

### Security and scopes

Until another maintainer joins, changes can reach `main` without a second pair of
eyes, including changes to the release workflow. Continuous integration, the
public history of pull requests, signed release tags and the approval step before
publishing remain, but all depend on one person's accounts.

### Dependencies

None.

### Compatibility

No effect on users of the gem.

## Acceptance criteria

- `GOVERNANCE.md` contains the seven rules and says when they expire.
- `rfcs/README.md` lists the status "Accepted (founding period)".
- Each RFC decided during the period records its reasons, its unresolved
  objections and the answers to comments.
- Within 30 days of its formation, the first steering group publishes which RFCs
  it reopens.

## Drawbacks

- One person writes, decides and merges. This contradicts the "No single point of
  control" principle for as long as the period lasts.
- The founding maintainer accepts the rules that give him these powers.
- A later review can reopen decisions that code already relies on.

## Alternatives considered

- **Wait for three maintainers before accepting any RFC.** This blocks v0.0.3 and
  the work that depends on it, with no date, while accepted designs would help
  attract maintainers.
- **Appoint a temporary steering group of volunteers.** People without a record
  in the project would decide its foundations.
- **Skip the comment period while alone.** This removes the main opportunity for
  outside review.
- **Decide informally.** This contradicts the principle of written rules.

## Open questions

- Should the founding period have a maximum duration, after which these rules
  must be proposed again?
- Who handles a conduct report about the founding maintainer, who is currently
  the only enforcement contact? This RFC does not solve it.
- Should changes to the release workflow still require an outside review?

## Unresolved objections

None yet.

## Decision

| Field | Value |
|-------|-------|
| Outcome | Accepted |
| Date | 2026-12-04 |
| Decided by | Kevin Saison (founding maintainer) |
| Votes | 1 for, 0 against |

**Reasons:** With a single maintainer no steering group can be formed, and
without these rules no RFC could be decided. It was accepted before the
earliest decision date above: the 14-day comment period did not run. Nobody
else commented. The decider is also the author, and declares no employer
interest.
