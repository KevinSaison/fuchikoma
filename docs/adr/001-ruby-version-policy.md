# ADR 001: Ruby version policy

| Field | Value |
|-------|-------|
| Status | Accepted |
| Date | 2026-12-17 |
| Decided by | Kevin Saison (founding maintainer) |

## Context

The gem requires Ruby 3.4 or later, CI tests 3.4 and 4.0, and the accepted
RFCs assume 3.4 (RFC 003, for example, relies on Prism being a default gem).
The rule behind these numbers was not written in the repository: when a new
Ruby is added, and when an old one is dropped.

Ruby releases a new minor version every December and maintains each branch for
a limited time. On the date of this record, the
[official branch list](https://www.ruby-lang.org/en/downloads/branches/) says:

| Branch | Status | End of life |
|--------|--------|-------------|
| 4.1 | preview | not announced |
| 4.0 | normal maintenance | not announced |
| 3.4 | normal maintenance | not announced |
| 3.3 | security maintenance | expected 2027-03-31 |

## Decision

1. **Supported** means: a Ruby branch that is 3.4 or later and has not reached
   end of life. CI runs RuboCop, Steep and the tests on every supported branch
   that has had a stable release. Previews are not supported.
2. **The floor** is the oldest supported branch. It is the value of
   `required_ruby_version` in the gemspec, with no upper bound, and RuboCop
   targets the same version.
3. **A new Ruby** joins the CI matrix after its first stable release, and no
   later than the next Fuchikoma release. If Fuchikoma or a development tool
   does not work on it yet, the release notes say so.
4. **An old Ruby** is dropped after it reaches end of life, never before. The
   floor does not rise in a patch release. The changelog announces the new
   floor under "Removed".
5. **One development version.** `.ruby-version` names one exact version of the
   newest tested branch. The development image uses it, and the release
   workflow runs on the same branch.
6. **Changing the floor** changes the supported Ruby versions, so it goes
   through an RFC, as [GOVERNANCE.md](../../GOVERNANCE.md) requires. Adding a
   new branch under rule 3 applies this policy and needs no RFC.

## Consequences

- Features of a newer Ruby cannot be required while an older branch is
  supported. Code may use them only behind a check, with a path for the floor.
- With no upper bound, the gem installs on a Ruby that nobody has tested yet.
- Users of a Ruby past its end of life keep the releases that still allow it,
  but those releases get no new fix because of this.
- `test/ruby_version_policy_test.rb` checks that the gemspec, RuboCop,
  `bin/setup`, the CI matrix, the release workflow and `.ruby-version` agree.
  It cannot tell that a new Ruby came out or that a branch reached end of life:
  checking that stays a manual step.
- This record covers MRI (CRuby) only. JRuby and TruffleRuby are not tested
  and not supported.

## Alternatives considered

- **Support 3.3 too.** It only receives security fixes and is expected to reach
  end of life in March 2027, before Fuchikoma has a release people can use.
- **Require the newest Ruby only.** It would shorten the matrix but exclude
  applications on 3.4, including the Rails applications that sidecar mode is
  for.
- **Set an upper bound in the gemspec.** It would block every new Ruby until a
  Fuchikoma release, even when nothing is broken.
