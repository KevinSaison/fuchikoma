# Good first issues

The [`good first issue`](https://github.com/KevinSaison/fuchikoma/labels/good%20first%20issue)
label marks a task that someone new to Fuchikoma can finish without knowing the
rest of the project. GitHub also uses it to list these tasks on the
repository's [contribute page](https://github.com/KevinSaison/fuchikoma/contribute).

Fuchikoma has no framework code yet, so these tasks are mostly about the
documentation, the tests, the tooling and the benchmark harness. The list can be
empty.

## Taking a task

1. Pick an open issue with the label that nobody has claimed.
2. Comment on it to say that you are working on it. You do not need to wait for
   permission.
3. Set up your environment and open a pull request, as
   [CONTRIBUTING.md](../CONTRIBUTING.md) describes.
4. If you stop, say so on the issue. After 14 days without news or a pull
   request, someone else may take it.

Ask on the issue when something is unclear: a confusing task is a problem with
the issue, not with you. There is one maintainer, and no answer time is
promised.

## Labelling an issue

This part is for maintainers. Add the label only when all of these are true:

- **The outcome is stated.** The issue says what should be different, and how to
  check it with a command or a page to look at.
- **No design is left to decide.** Nothing that needs an
  [RFC](../rfcs/README.md) or an [ADR](adr/README.md).
- **It is small and self-contained.** One logical change, roughly under 100
  changed lines, that needs no other open issue first.
- **The development container is enough.** No paid service, secret, special
  hardware or access to the repository settings.
- **It is safe to learn on.** Not a security problem (see
  [SECURITY.md](../SECURITY.md)), not the release or publishing workflow, not
  governance or licence text, and no new dependency.

Keep small tasks for newcomers: when an issue meets these conditions and is not
urgent, do not fix it yourself straight away.

### What the issue should contain

```markdown
## What is wrong or missing

## Where
The files to look at.

## Done when
A result that can be checked, with the command if there is one.

## Helpful to know
Links, and anything that would take a newcomer long to find.
```

### Keeping the list honest

Before each release, go through the labelled issues: close those that are done,
remove the label from those that turned out to be harder than expected, and free
those whose claim has lapsed.
