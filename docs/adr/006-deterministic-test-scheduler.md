# ADR 006: the deterministic scheduler for tests

| Field | Value |
|-------|-------|
| Status | Accepted |
| Date | 2026-12-28 |
| Decided by | Kevin Saison |

## Context

[RFC 001](../../rfcs/001-fiber-runtime.md) asks for a scheduler for tests that
"uses a virtual clock and a seed to order runnable tasks", so that the same
seed gives the same interleaving for what the scheduler controls.

## Decision

1. **It is the default adapter with another selector and other timers.**
   `Scheduler::Deterministic` extends `IOEvent`, on the pure Ruby selector of
   `io-event` on every platform, and passes the same contract tests.
2. **The seed orders what is ready**: tasks started, woken, yielding,
   interrupted, and time limits that are due together. What an IO makes ready
   keeps the order `IO.select` gives it.
3. **Time moves only when nothing can run**, and jumps to the next time limit.
4. **It waits a little for the outside before it moves time**: one millisecond
   when a fiber waits for an IO, and one second when a thread started since the
   scheduler was created is alive. A thread that lets the second pass is not
   waited for again.
5. **Blocking operations run on the loop**, not on a pool of threads.
6. **Tests use `Fuchikoma::Testing.run`**, from `require "fuchikoma/testing"`,
   which the library does not load by itself. The seed is 0, or the
   `FUCHIKOMA_SEED` environment variable: a test does the same on each run
   unless it asks for other seeds. The failure of a supervised task fails the
   run. `Runtime.run` takes a `scheduler:` for this.
7. **`Task#join` with a time limit waits on a condition variable**, because
   Ruby times `Queue#pop` on the real clock.

## Consequences

- A seed may give an order that the default adapter never produces. A task
  that has just started a child can, for one, be cancelled before the call that
  started it returns. An adapter is allowed that order.
- The guarantee stops at the outside: threads, processes, and IO from another
  process. A peer that takes more than the time of point 4 finds a time limit
  already over.
- `Process.clock_gettime` and `Time.now` tell the real time. A loop that sleeps
  until the monotonic clock reaches a value moves virtual time far ahead.
- When the time of a `Queue#pop` or `SizedQueue#push` with a timeout runs out,
  the test sleeps what is left of it in real time. `IO.select` and
  `Thread#join` with a timeout also take real time.
- A test in which every fiber waits and nothing can wake them hangs. The
  deadlock report of RFC 001 is not written.
- There is no helper for RSpec, and none that sends requests: the cahier des
  charges asks for both later (F22).

## Alternatives considered

- A selector written from scratch: more to keep in step with Ruby than a
  subclass of one that `io-event` maintains.
- A seed drawn at random for each run, printed on failure: it finds more, and
  makes a suite that fails once in a while.
- Real time, with the seed ordering tasks only: tests stay slow, and time
  limits still race.
