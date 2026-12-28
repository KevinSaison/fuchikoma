# ADR 004: graceful shutdown

| Field | Value |
|-------|-------|
| Status | Accepted |
| Date | 2026-12-28 |
| Decided by | Kevin Saison |

## Context

[RFC 001](../../rfcs/001-fiber-runtime.md) gives the steps of a shutdown: stop
accepting work, wait up to `drain_timeout`, cancel the remaining tasks, wait up
to `cancel_grace` and exit. It does not say what starts a shutdown, what
happens to a connection that waits for its next request
([ADR 003](003-keep-alive.md)), or how a library that runs the loop can exit.

## Decision

1. **A shutdown is started by `Fuchikoma::Runtime.shutdown`**, or by SIGINT or
   SIGTERM when `run` is given `signals: true`. Signals are left alone
   otherwise.
2. **Only the first signal is taken.** Its handler puts back the handlers that
   were there before, so that a second one kills a process that has none of its
   own, even when the loop is blocked.
3. **A server drains**: it stops accepting, closes its listening socket, and
   ends the reading side of the connections that wait for a request. Those busy
   with one answer it with `Connection: close`.
4. **The library does not exit the process.** `run` returns: with the value of
   its block, or nil when tasks had to be cancelled.
5. **A task that has not stopped after `cancel_grace` is given up**: it is
   reported with `Fuchikoma::TaskNotStopped`, its `ensure` blocks do not run,
   and the loop ends. A cancelled task has 0.1 s at least.

## Consequences

- A request that reaches an idle connection while it is being closed is lost.
  A client can send an idempotent one again.
- A task that has nothing to do with the servers, such as a periodic one that
  never ends, is cancelled after `drain_timeout`, so every shutdown takes that
  long.
- A process manager that sends SIGTERM twice gets no drain.
- A loop held by a computation cannot shut down: the first signal then has no
  effect.
- What is given up stays in memory until the process ends.
- `run` does not read `config.runtime` yet: the two times are its keyword
  arguments, with the same defaults.

## Alternatives considered

- Cancelling the idle connections instead of ending their reading side: a
  request already received would be dropped.
- A second signal that cancels the tasks at once: it needs a loop that still
  turns, which is when a second signal matters least.
- Exiting the process from the library: the caller could not release anything.
