# RFC 001: Fiber runtime and what blocks or yields

| Field | Value |
|-------|-------|
| Status | Accepted (founding period) |
| Author | Kevin Saison (KevinSaison) |
| Pull request | None (single maintainer, see RFC 000) |
| Roadmap release | v0.0.3 |
| Comment period opened | 2026-12-02 |
| Earliest decision date | 2026-12-16 (opening date plus 14 days) |

## Summary

A Fuchikoma process runs one event loop on one thread, using Ruby's
`Fiber::Scheduler` interface. Every connection, request, job and WebSocket runs
in its own fiber. Waiting that Ruby reports to the scheduler yields to other
fibers; everything else blocks the whole loop and must be moved to a bounded
thread pool or avoided. The default scheduler is built on the `io-event` gem,
which becomes the first runtime dependency.

## Motivation

Ruby has had a fiber scheduler interface since Ruby 3.0, yet mainstream Ruby
applications still serve requests with threads and processes. Fuchikoma's goal is
to serve many slow, waiting requests from one process without asynchronous
syntax in application code.

This only works if everyone knows what yields. One call that does not yield
delays every request, job and socket of the process.

The targets this design must meet are:

- 10,000 concurrent requests waiting 200 ms on an upstream service, in one
  process, with less than 1 GB of memory and a p95 latency under 400 ms;
- 1,000 concurrent idle connections under 150 MB.
### Non-goals

- The HTTP/1.1, HTTP/2, TLS and WebSocket protocols.
- The scope object (RFC 003), and persistence and connection pools (RFC 004).
- The design of the job queue.
- Using several cores, Ractors or `Ruby::Box`.
## Proposal

### Execution model

- The runtime installs one scheduler, with `Fiber.set_scheduler`, on one thread:
  the **loop thread**.
- Each connection and each request runs in its own fiber, including each HTTP/2
  stream. Each job and each WebSocket connection does too.
- Scheduling is cooperative. A fiber keeps the loop until it waits through the
  scheduler or finishes. The runtime never preempts it.
- Application code is ordinary sequential Ruby, with no `async` or `await`.
### Tasks and supervision

A **task** is a fiber managed by the runtime. Tasks form a tree:

- a task started inside another task is its child;
- a parent does not finish before its children have finished;
- cancelling a task cancels its children.
Connection, request, job and WebSocket tasks are **supervision boundaries**:
their errors are reported and never fail their parent, so one failing HTTP/2
stream does not end its connection.

For a task created with `spawn`:

- `wait` raises the task's error in the caller;
- if nobody waits for a failed child, its parent fails with that error;
- a parent that raises cancels its children and waits for them to finish;
- `wait` on a cancelled task raises `Fuchikoma::TaskCancelled`.
Application code starts concurrent work through `Fuchikoma::Runtime`, not with
`Fiber.new`, `Fiber.schedule` or `Thread.new`, so that every task is supervised.

### Public interface

This example describes the proposed interface. It will run once implemented.

```ruby
Fuchikoma::Runtime.run do
  user = Fuchikoma::Runtime.spawn { fetch_user }
  orders = Fuchikoma::Runtime.spawn { fetch_orders }

  report = [user.wait, orders.wait]

  # Work that would block the loop runs on the thread pool.
  Fuchikoma::Runtime.offload { render_pdf(report) }
end
```

```rbs
module Fuchikoma
  class Cancelled < Exception
  end

  class TaskCancelled < StandardError
  end

  module Runtime
    def self.run: [T] () { () -> T } -> T

    def self.spawn: [T] (?name: String?) { () -> T } -> Task[T]

    def self.offload: [T] () { () -> T } -> T

    class Task[T]
      def wait: () -> T

      def cancel: () -> void

      def finished?: () -> bool
    end
  end
end
```

- `run` starts the loop, runs the block as the root task and returns its value
  once all tasks have finished.
- `spawn` starts a child task. It must be called inside `run`.
- `offload` runs the block on the thread pool and suspends only the calling
  task. Calling it inside an offloaded block raises an error.
- Time limits use the standard `Timeout.timeout`, which the scheduler supports
  through its `timeout_after` hook. No new interface is added for them.
Configuration, with proposed defaults:

| Setting | Default | Meaning |
|---------|---------|---------|
| `runtime.max_connections` | 10,000 | Above this, the server stops accepting |
| `runtime.offload_threads` | Number of processors, at least 4 | Size of the thread pool |
| `runtime.offload_queue` | 1,000 | Waiting offloads before callers are suspended |
| `runtime.stall_threshold` | 0.1 s | A loop held longer than this is reported |
| `runtime.drain_timeout` | 30 s | Time given to tasks to finish at shutdown |
| `runtime.cancel_grace` | 5 s | Time given to cancelled tasks to clean up at shutdown |

### What yields and what blocks

The observations below were made on Ruby 3.4.1 and 4.0.1 on Linux, with a minimal
`IO.select` scheduler. A second fiber woke every 10 ms while one operation
waited or computed, usually for about 0.2 s. The test script is
[`fiber_probe.rb`](001-fiber-runtime/fiber_probe.rb). Name resolution, with a resolver slowed to 0.3 s, connections that
hang and cancellation in a nested fiber were tested separately. Results can differ with another scheduler, operating system or Ruby
version.

**Yields.** Other fibers kept running. `IO.select`, process waits and name
resolution did so because the test hooks wait on another thread; the default
adapter must not wait for them on the loop thread.

| Operation | Scheduler hook |
|-----------|----------------|
| `sleep` | `kernel_sleep` |
| Reading a pipe or a socket, connecting to an IP address | `io_wait` |
| `IO.select` | `io_select` |
| `Process.wait`, `system`, backticks | `process_wait`, `io_wait` |
| Contended `Mutex#lock`, `Queue#pop`, `Thread#join` and `Thread#value` | `block`, `unblock` |
| `Addrinfo.getaddrinfo` | `address_resolve` |
| `Timeout.timeout` around code that waits | `timeout_after` |

**Blocks.** Other fibers stopped, entirely or almost, until the operation ended.

| Operation | What to do |
|-----------|------------|
| `TCPSocket.new` with a host name, hence also `Net::HTTP`, under the default "fast fallback" | The runtime sets `Socket.tcp_fast_fallback = false`, after which both yielded |
| A Ruby loop or other computation | Run it in another process, or split it and call `sleep(0)` between pieces. A job does not help: it runs on the loop thread |
| C code that releases Ruby's global VM lock but does not tell the scheduler, for example `usleep` through Fiddle | `offload` |
| C code that keeps that lock, for example `OpenSSL::KDF.pbkdf2_hmac` and `scrypt` in the tested versions | A thread does not help. Use another process, or a library shown by test to release the lock |
| `File#flock` while another process holds the lock | `offload`, or poll with `File::LOCK_NB` |
| `File.open` on a FIFO with no writer | `offload` |

**Depends on the scheduler.**

| Operation | Observation |
|-----------|-------------|
| `Timeout.timeout` around a Ruby loop | With a `timeout_after` hook that can only act when the task waits, the limit was not enforced. Without the hook, Ruby interrupted the loop |
| `Zlib.deflate` of 32 MB | Blocked without `blocking_operation_wait`. Yielded with it, but took about 40% longer when each of about 2,000 internal steps started a new thread |
| Reading regular files | The read blocked, with or without `blocking_operation_wait`; only opening the file went through that hook |

The default adapter implements `timeout_after`, so **time limits are
cooperative**: they take effect only when the task waits.

`io-event` also contains an `io_uring` backend that submits file reads
asynchronously. It has not been tested for this RFC.

Gems with C extensions, including database drivers, cannot be classified in
general. Each one Fuchikoma supports must be tested.

### Moving blocking work off the loop

`offload` runs the block on a bounded pool of threads that have no scheduler.

- It helps when the work waits, or runs C code that releases Ruby's global VM
  lock.
- It does not help C code that keeps the lock.
- It helps little for pure Ruby computation, which still competes for the lock:
  in our test the second fiber woke about 3 times instead of 20.
- Each block sees a copy of its caller's `Fiber[]` storage, discarded afterwards.
  A reused thread would otherwise keep the values of another request.
- Cancelling the caller stops the wait, not the thread. The block finishes and
  its result is discarded.
- The block must not use objects that only its caller may use, such as a locked
  `Mutex`.
The framework offloads its own blocking work only where a test shows that this
helps. A password hashing library must pass that test. The runtime does not try
to detect and offload application code automatically.

### Detecting a blocked loop

A watchdog thread measures how long the loop thread goes without returning to the
scheduler. Beyond `runtime.stall_threshold`, the runtime emits a warning with the
duration, the task name and the backtrace of the loop thread. It does not
interrupt the task. A C call that keeps the global VM lock also stops the
watchdog, which can then only report afterwards.

### Context and fiber safety

- `Fiber[]` storage carries observability data only, such as the request id.
  A child task sees the parent's values, and assigning a key in a child does not
  change the parent. A mutable object stored there is shared, so the runtime
  stores frozen values only.
- The scope object is **not** carried by `Fiber[]` storage. RFC 003 defines how
  it is passed.
- `Thread.current[]` is local to a fiber. Thread variables, global state and
  class-level caches are shared by every fiber of the loop.
- State shared between fibers can change at any point where a task yields. Use
  `Mutex` or `Queue`, which work between fibers, and avoid holding a lock while
  waiting on the network.
- Calling `fork` inside a task is not supported. Use `Process.spawn`.
### Cancellation, limits and shutdown

- Cancelling a suspended task raises `Fuchikoma::Cancelled` where it waits, so
  `ensure` blocks run. A task that is not waiting receives it at its next wait. A
  task that never waits cannot be cancelled.
- The task may be waiting in a nested fiber, for example inside an external
  `Enumerator`. The exception must be raised in the fiber that waits: in our test,
  raising it in the task's own fiber failed.
- `Fuchikoma::Cancelled` is not a `StandardError`, so a bare `rescue` does not
  swallow it. Code that rescues it must raise it again.
- A client that disconnects cancels its request task.
- At `runtime.max_connections`, the server stops accepting until a connection
  closes. This limit and the offload queue limit do not bound the number of
  spawned tasks, or of callers waiting for a place in the queue.
- On shutdown, the runtime stops accepting work, waits up to
  `runtime.drain_timeout`, cancels the remaining tasks, waits up to
  `runtime.cancel_grace` and exits.
### Scheduler and backend

The runtime depends on an adapter, `Fuchikoma::Runtime::Scheduler`, which is a
Ruby fiber scheduler with `run` and `close`. The default adapter is Fuchikoma
code that implements these hooks:

`fiber`, `kernel_sleep`, `block`, `unblock`, `yield`, `io_wait`, `io_read`,
`io_write`, `io_pread`, `io_pwrite`, `io_select`, `io_close`, `process_wait`,
`address_resolve`, `timeout_after`, `blocking_operation_wait`, `fiber_interrupt`
and `close`.

It uses the selectors of `io-event` for input, output and process waits, and its
timers. Which input and output operations a selector provides depends on the
platform. `offload` uses Fuchikoma's own thread pool.
`blocking_operation_wait` uses `IO::Event::WorkerPool`, which is built only when
Ruby provides the C function it needs: it was available on Ruby 4.0.1 and not on
3.4.1. Where it is missing, the adapter leaves the hook out and those operations
block.

Hooks that a Ruby version does not call are simply unused. A published contract
test suite checks any adapter against the "What yields and what blocks" tables.

*Added on 2026-12-23, while implementing the adapter. It adds a requirement on
adapters and changes no decision above.* An adapter keeps a reference to every
fiber it suspends until it resumes it. Ruby does not mark a fiber that waits for
a `Queue` or a thread, and resuming it after it was garbage-collected crashed
Ruby 3.4.9, 4.0.10 and master
([Ruby bug #22532](https://bugs.ruby-lang.org/issues/22532)). The contract test
suite for adapters is to check this.

*Added on 2026-12-25, while implementing tasks. It adds a method to the adapter
interface.* Besides `run` and `close`, an adapter has
`interrupt_tagged(tag, exception)`, which raises the exception in the fibers that
wait with that tag under `Fiber[:fuchikoma_task]`. The runtime cancels a task
this way, also when it waits in a nested fiber. The tag is the number of the
task, a frozen value.

A **deterministic scheduler** for tests uses a virtual clock and a seed to order
runnable tasks. The same seed gives the same interleaving for work the scheduler
controls; external input, processes and threads are outside this guarantee.

### Behaviour and errors

| Situation | Behaviour |
|-----------|-----------|
| `spawn` outside `run` | Raises an error that names the cause |
| `run` inside `run` | Raises an error |
| `offload` inside an offloaded block | Raises an error |
| Error in an offloaded block | Raised again in the calling task |
| Offload queue full | The caller is suspended until a place is free |
| Time limit reached while waiting | `Timeout::Error` raised in the task |
| A task ignores cancellation during shutdown | The process exits after the cancel grace and reports the task |
| Every task waits and nothing can wake them | Reported as a deadlock |

## Impact

### Concurrency

This RFC defines it: see "What yields and what blocks". All framework code that
runs on the loop thread must be fiber-safe and must not block.

### Security and scopes

- One blocking call, or one input that triggers a long computation, delays every
  user of the process. Parsers need size and time limits.
- The connection limit and the offload queue bound some memory use. Spawned tasks
  and HTTP/2 streams also need limits.
- Data left in shared state can leak between requests. Keeping the scope out of
  implicit storage reduces this risk.
### Dependencies

`DEPENDENCIES.md` asks for the following entry. It is added in the commit that
introduces the dependency.

- **Used for:** the selectors and timers of the default fiber scheduler, and its
  worker pool where available.
- **Why not the standard library or our own code:** Ruby provides the scheduler
  interface but no implementation. Efficient `epoll`, `kqueue` and `io_uring`
  backends require native code.
- **Alternatives considered:** the `async` gem, which adds `console` and
  `fiber-annotation` besides `io-event` and brings its own task model; a pure
  Ruby scheduler on `IO.select`, not expected to meet the connection target; our
  own native extension.
- **Licence:** MIT.
- **Maintenance:** the socketry project; version 1.22.3 in its repository when
  this RFC was written. How to report vulnerabilities is to be confirmed before
  the dependency is added.
- **Version constraint:** `~> 1.22`.
- **Added in:** v0.1.0, this RFC.
- **Removal plan:** replace the default adapter with another implementation that
  passes the contract suite.
`io-event` declares no runtime dependency. It has a native extension, so
installing Fuchikoma may need a C compiler.

### Compatibility

- Ruby 3.4 and later. The scheduler interface still changes between versions, so
  continuous integration runs the contract suite on each supported version.
- Linux and macOS; Windows through WSL.
- Libraries that block, or that keep state in thread variables, can misbehave. A
  compatibility list and a check for blocking calls are later work.
- No existing user code is affected: there is no framework code yet.
## Acceptance criteria

- A hello-world application answers requests, and one process holds 10,000 idle
  connections.
- The load test with 10,000 concurrent requests and a 200 ms upstream stays under
  1 GB of memory with a p95 latency under 400 ms.
- A test for each row of the three "what yields" tables runs on every supported
  Ruby, with the default adapter.
- Connecting to a host name with a slow resolver does not stop other tasks.
- 1,000 concurrent idle connections use less than 150 MB.
- A task that holds the loop for longer than the threshold produces a warning
  with its backtrace.
- A cancelled task runs its `ensure` blocks, and so do its children, including
  when it waits in a nested fiber.
- Offloaded blocking work that releases the VM lock lets other tasks progress.
- An offloaded block sees its caller's request id.
- Two runs of a concurrency test with the same seed give the same order.
- `DEPENDENCIES.md` lists `io-event`.
## Drawbacks

- One blocking call affects the whole process, which is easy to cause and not
  obvious in code review.
- One loop uses one core for Ruby code.
- Cancellation raised at a waiting point can interrupt code that does not expect
  it, including cleanup that itself waits.
- A native dependency from the socketry project becomes critical to Fuchikoma.
## Alternatives considered

- **Threads and processes.** Well understood and tolerant of blocking code, but
  each waiting request holds a thread, and this is the model Fuchikoma sets out
  to change.
- **Depending on `async`.** Mature and complete, but its task model would become
  part of Fuchikoma's public behaviour.
- **Writing the whole backend.** Full control, at a cost a single maintainer
  cannot bear.
- **Ractors.** Still experimental.
- **Offloading every call that might block.** Hides the cost and cannot be done
  reliably.
## Open questions

- How should a process use several cores: several processes, or several loop
  threads?
- Where should heavy computation run, since jobs share the loop?
- Should Ruby 3.4 run `blocking_operation_wait` work on the offload pool instead
  of leaving the hook out?
- Should changing `Socket.tcp_fast_fallback`, a process-wide setting, be left to
  the application?
- Should there be a limit on the number of tasks?
- Is 100 ms the right stall threshold, and should development use a lower one?
- Should `Timeout.timeout` be recommended, given that it raises at any waiting
  point?
- Should cancellation be delayed while an `ensure` block is running?
- Should file operations go to `io_uring` or to threads, and what happens on
  macOS?
- Are the proposed default limits reasonable?
## Unresolved objections

None yet.

## Decision

| Field | Value |
|-------|-------|
| Outcome | Accepted (founding period) |
| Date | 2026-12-04 |
| Decided by | Kevin Saison (founding maintainer) |
| Votes | 1 for, 0 against |

**Reasons:** It settles the execution model that v0.1.0 is built on. It was
accepted before the earliest decision date above: the 14-day comment period did
not run. Nobody else commented. The decider is also the author, and declares no
employer interest.

