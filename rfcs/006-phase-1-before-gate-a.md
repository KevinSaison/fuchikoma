# RFC 006: Phase 1 starts while gate A is open

| Field | Value |
|-------|-------|
| Status | Proposed |
| Author | Kevin Saison (KevinSaison) |
| Pull request | None (single maintainer, see RFC 000) |
| Roadmap release | v0.1.0 |
| Comment period opened | 2026-12-23 |
| Earliest decision date | 2027-01-06 (opening date plus 14 days) |

## Summary

Phase 1 (v0.1.x and v0.2.x) may be built and released while gate A is open.
Gate A becomes a condition for starting phase 2: no v0.3.x work is merged and
no v0.3.x version is released before gate A and gate B are both passed. The
requirements of gate A do not change.

## Motivation

`GOVERNANCE.md` says that each phase ends with a gate that must be passed before
the next phase starts, and the roadmap says that phase 1 does not start before
gate A. Gate A asks for three maintainers from at least two employers and a
fiscal host. One person cannot produce either, and there is no date for them.

The project can wait and write no framework code, or build something that
possible maintainers can read, run and criticise. This RFC proposes the second,
and says where it stops.

The work has already started. The first two commits of v0.1.0 were merged into
`main` on 2026-12-22 and 2026-12-24, before this RFC was committed and against
the rule above. This RFC does not make them compliant after the fact, it records
the departure. As first written, it also said that no further phase 1 commit
would be merged before the decision. That was not kept: the rest of v0.1.0 was
merged between 2026-12-26 and 2026-12-29, during the comment period. v0.1.0,
which holds phase 1 code, was then released on 2026-12-30, before the decision,
while this RFC still said that no such release would be made. The maintainer
chose to release it. A version published on RubyGems.org can be yanked but not
taken back. This RFC will not be decided before 2027-01-06.

Gate A is not late at the time of writing: phase 0 was planned as months 0 to 3,
and the first commit is dated 2026-11-23.

### Non-goals

- Changing what gate A or gate B require.
- Changing the rules on assets, money and neutrality, on removal, or on the
  composition and voting of the steering group.
- Changing who decides RFCs. RFC 000 still applies until gate A.

## Proposal

1. **Phase 1 may start.** Phases 1a and 1b may be implemented and released while
   gate A is open.
2. **Phase 2 may not.** No work that the roadmap lists under phase 2 or later,
   under any version number, is merged into `main` or released until gate A and
   gate B are both passed.
3. **It is said where users look.** While gate A is open, the README banner, the
   changelog entry and the announcement of each release say that gate A is open
   and that the project has a single maintainer.
4. **No production claim.** While gate A is open, no release is described as
   ready for production.
5. **The sidecar demo is experimental.** It reads the session cookies of a Rails
   app with a shared secret. Until a person other than its author has reviewed
   that code, its documentation says that nobody has.
6. **Progress on gate A is public.** One public discussion lists what has been
   done towards maintainers and a fiscal host. Each release updates it.

If gate A is still open when gate B is passed, or on 2027-06-30, whichever
comes first, work on new features stops. Fixes and security fixes continue.
Lifting the stop takes a new RFC.

The exception covers the features that the roadmap lists for v0.1.x and v0.2.x,
with the additions of RFC 003, 004 and 005, on the day of the decision.

### Public interface

No change to the code or to the API of the gem.

### Changes to apply on acceptance

In `GOVERNANCE.md`, under "Releases and gates", after the rule about gates:

> As an exception adopted through RFC 006, phase 1 may start while gate A is
> open. Phase 2 may not start before gate A and gate B are both passed. If gate A
> is open when gate B is passed, or on 2027-06-30, new features stop until a new
> RFC is accepted.

In `docs/ROADMAP.md`:

- phase 1a: "Does not start before gate A." becomes "May start while gate A is
  open, see RFC 006.";
- phase 2a: add "Does not start before gates A and B.";
- v0.5.2: `docs(rfc): RFC 006 slice layout prepared for Ruby::Box isolation`
  loses its number, which this RFC takes;
- "Status": "the phase 1 work below does not start" becomes "phase 1 may start,
  see RFC 006";
- v0.0.6 stays listed as open.

`docs/ANNOUNCEMENT.md` says that v0.1.0 does not start before gate A. It gets a
dated note that points to this RFC, and its text is not rewritten.

### Behaviour and errors

| Situation | What happens |
|-----------|--------------|
| Gate A is passed during phase 1 | The founding period ends, and this exception has no further effect |
| Gate A is open when gate B is passed, or on 2027-06-30 | New features stop |
| This RFC is rejected | Phase 1 code already on `main` is reverted, and phase 1 waits for gate A. v0.1.0 is already published, and stays unless it is yanked |
| Gate A slips by more than one quarter | `GOVERNANCE.md` asks to cut scope. This RFC does not replace that rule |

## Impact

### Concurrency

None.

### Security and scopes

Phase 1 contains the parts where a mistake costs the most: an HTTP parser, the
scope object and the reading of another application's session cookies. Under
this RFC they can be released with one maintainer, one person monitoring the
security address and no independent human review. Much of the code is written
with the help of an AI assistant, which is not a second maintainer.

### Dependencies

None.

### Compatibility

No effect on users of released versions. Versions below 1.0.0 give no
compatibility promise.

## Acceptance criteria

- `GOVERNANCE.md`, `docs/ROADMAP.md` and `docs/ANNOUNCEMENT.md` contain the
  changes above.
- While gate A is open, nothing listed under phase 2 or later is on `main`, no
  release claims to be ready for production, and the sidecar documentation says
  that its code has had no review by another person.
- Each release made while gate A is open says so in the three places of rule 3.
- The public discussion of rule 6 exists and is linked from the README.

## Drawbacks

- It weakens the gate. The requirements stay, but the moment they bite moves
  from before the first framework code to after the whole of phase 1.
- It lengthens the founding period in practice: one person decides more RFCs,
  alone.
- The later review cannot undo it: the first steering group forms after gate A,
  when the code has been released.
- It lengthens the time during which the repository and the name are held in
  trust. No rule listed in rule 6 of RFC 000 is changed.
- A rule set aside once is easier to set aside again, including by this stop.
- Releases from a single maintainer may gain users who depend on one person.

## Alternatives considered

- **Keep the rule and stop coding until gate A.** It follows the written rules.
  It was not proposed because it has no date, and there is little to show to a
  possible maintainer. The first commit of v0.1.0 would stay unreleased.
- **Allow v0.1.x only.** A smaller exception, with a first stop much earlier. It
  leaves out the sidecar demo, which is how the plan expects first users. This
  is the main alternative.
- **Lower gate A**, for example to two maintainers. `GOVERNANCE.md` asks to cut
  scope rather than lower a gate, and fewer maintainers would not give the
  control the gate is there for.
- **Change nothing and keep merging.** The written rules would be ignored
  without saying so.

## Open questions

- Should the exception cover v0.1.x only?
- Does moving the moment of gate A touch the neutrality of the project? If it
  does, RFC 000 does not let the founding maintainer decide it, and it waits for
  a steering group.
- Is 2027-06-30 the right date for the stop?
- Should the sidecar demo wait for an outside review instead of saying that it
  has none?

## Unresolved objections

None yet.

## Decision

| Field | Value |
|-------|-------|
| Outcome | |
| Date | |
| Decided by | |
| Votes | |

**Reasons:**
