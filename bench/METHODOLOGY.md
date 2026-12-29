# Benchmark methodology

Methodology version 2. This file says how the harness in `bench/` measures,
which rules a published report must follow, and how to reproduce one. It
describes what the code does today; where a rule is a choice and not a fact, it
says so. `bench/README.md` is the reference for the commands and the contract of
each scenario.

Since version 2 of this methodology, Fuchikoma appears in one scenario, `hello`.
It says nothing about Fuchikoma on the other three.

## What the benchmarks are for

The harness exists so that no speed claim about Fuchikoma is made without
numbers anyone can reproduce. Its first report puts Rails, Rage, Roda and Hanami
side by side on four scenarios: `hello`, `json`, `slow_upstream` and
`routes_10k`. Fuchikoma joins them one scenario at a time, with the same rules,
as it gets what each one needs.

A report shows how applications written for this harness behaved on one
machine, under one load, on one day. It does not rank the frameworks, and it is
not advice on which to choose. Real applications spend their time elsewhere.

## Rules for the reference applications

- **The contract is the scenario.** Each application answers the requests of
  `bench/README.md` byte for byte, and `bench/bin/check` verifies it, including
  the serial numbers of the upstream. A measurement is made only on a process
  that passed the check.
- **Same work.** `bench/apps/shared.rb` holds the JSON records, the upstream call
  and the route bodies, so the four reference applications differ only in how their
  framework receives a request and renders a response.
- **No caching** of bodies or upstream answers, and no precomputed responses. The
  check cannot see this; reading the code is what enforces it.
- **Each framework in its own idiom.** Routes, controllers and server are written
  the way the framework's documentation does. Rails is API-only. Rage runs on its
  own server, Iodine; the other three run on Puma with one configuration.
- **Same settings.** One process, YJIT on, production mode, log level `warn`, no
  log line per request. The environment variables are in `bench/README.md`;
  production mode and YJIT cannot be changed by a run.
- **Every upstream call opens a new connection**, with `Net::HTTP`, and none of
  the applications pools connections. This is a choice, made so that all four do
  the same thing. An application with a connection pool would do better on
  `slow_upstream`, and no pooled variant is measured.
- **Pinned versions.** Each `Gemfile` pins the framework and its server. The
  `Gemfile.lock` files are not committed, so the gems that those versions depend
  on can differ between two installs. Every `results.json` records the locked
  versions of the install it ran on, and the report shows them.

These applications were written by the maintainer with the help of Claude, and
nobody else has read them yet. Anyone who thinks one is written unfairly against its framework should
open an issue; a correction changes the methodology version only if it changes
what is measured.

### What the Fuchikoma figure is, and is not

The application is `bench/apps/fuchikoma/server.rb`. It runs on Fuchikoma's own
server and HTTP handler, from the working tree of the commit that
`results.json` names, with the default limits.

- **It does less work than the others.** Fuchikoma has no router, controller or
  middleware yet. The block compares the path itself and returns an Array. The
  other four go through their framework's routing. A higher rate or a smaller
  memory is expected from that alone, and is not a result about frameworks.
- **It is not measured through Rack.** The Rack adapter of Fuchikoma is not part
  of this scenario.
- **It runs one request per fiber in one process**, and has no thread setting:
  `BENCH_THREADS` does not apply, and a run with `BENCH_WORKERS` above 1 fails.
- **It closes a connection after 1,000 requests**, its default. Puma does after
  999, its own.
- **The `io-event` selector depends on the machine**: `io_uring` where it was
  compiled in, else `epoll` on Linux. The application prints it in its log,
  `results.json` does not hold it, and two machines that differ there do not
  measure the same code. The Docker image installs no `liburing`.

## What a measurement is

`bench/bin/run` does the following, for each run, each application and each
scenario, in this order. The runs are the outer loop, so a machine that drifts
over the hour does not favour the application that happens to go first.

1. The upstream is started once for the whole run, and stopped at the end.
2. A new application process is started in its own process group. For
   `routes_10k` it declares the 10,000 routes; for the others it does not. The
   run waits up to 60 seconds for the port to open; a boot time is not measured.
3. `bench/bin/check` verifies the scenario on that process.
4. wrk warms the process up, then measures it. Both use the same script, the same
   number of connections and the same kinds of requests (see below). The warm-up
   result is thrown away.
5. The resident memory of the process and its children is read from `/proc`.
6. The process group receives `TERM`, and `KILL` after 15 seconds. The next
   measurement starts a new process: no warm-up carries over between scenarios,
   runs or applications.

If the check fails, or the server does not start, or wrk fails, that pair is
recorded with an `error` and is not measured again in this run. The command then
exits with status 1, and a report with an error is not published as a
comparison.

### The load

wrk runs with two threads and keeps its connections open for the whole time,
sending the next request when the previous answer arrives (a closed loop):

| Scenario        | Connections | Paths                                               |
| --------------- | ----------- | --------------------------------------------------- |
| `hello`         | 64          | `/hello`                                            |
| `json`          | 64          | `/json/:seed`, seed drawn from 1 to 1,000,000       |
| `slow_upstream` | 1,000       | `/slow/:id`, id drawn from 1 to 1,000,000           |
| `routes_10k`    | 64          | four levels, prefix `a` to `j`, values 1 to 999,999 |

Each wrk thread draws its paths from its own fixed seed, so two runs ask for the
same requests. A request that takes longer than the wrk timeout (10 seconds by
default), a connection error, or an answer with a status of 400 or more is
counted by wrk; any such count makes the measurement not `clean`. wrk does not
count a `3xx`: that an application answers `200` is what the check verifies, once,
before the load.

### Warm-up rules

A Ruby process is slow at first: YJIT compiles the methods it sees run often,
the memory allocator and the garbage collector settle, and each framework fills
its own caches on the first requests. A measurement that starts on a cold
process measures that, not steady state.

- The warm-up uses the **same load as the measurement**: same script, same
  connections, same kinds of paths. It is not a lighter, different request.
- The warm-up is **discarded** whole. Only the second wrk run is kept.
- The warm-up is **per process**. Since every measurement starts a new process,
  every one has its own warm-up. An application is never warmed up by an earlier
  scenario.
- **Minimums for a published report:** a warm-up of at least 10 seconds and a
  measured time of at least 30 seconds, which are the defaults of `bench/bin/run`.
  A shorter warm-up needs a reason, written in the report.
- On `slow_upstream` each request takes at least 200 ms. The measured time must
  stay far longer than that, or the slowest requests are still waiting when wrk
  stops and are not counted.

What the warm-up does not do: nothing checks that the process has reached a
steady state. The harness cannot tell that 10 seconds was enough for a given
application. The `results.json` records the warm-up length (`warmup_seconds`) so
a reader sees it, and a reader who doubts it can run the harness again with a
longer `--warmup` and compare the medians.

### How runs are put together

The summary and the report use the **median** of the runs for the rate, the 99th
percentile latency and the memory, and show the range of the rates. With an even
number of runs the median is the upper of the two middle values. The harness does
not compute a confidence interval, and three runs would not give a reliable one.

## What a published report must contain

A report is published only if it meets all of these:

1. The four reference applications on all four scenarios, and Fuchikoma on those
   it serves, at least **3 runs** each, with the defaults of `bench/bin/run` or a
   stated reason for each difference. A report that shows Fuchikoma says beside
   its figure what "What the Fuchikoma figure is, and is not" says, and names the
   selector.
2. No `error` entry, and every measurement `clean`.
3. The application, wrk and the upstream **pinned to three different CPUs**
   (`--app-cpus`, `--load-cpus`, `--upstream-cpus`), on a machine that has at
   least one more CPU for the system. On a machine with SMT, the three CPUs are on
   three different physical cores: `lscpu -e` shows which logical CPUs share a
   core.
4. A machine that is otherwise idle for the whole run.
5. Any pair whose range over the runs is wider than 10% of its median is run
   again once on a quiet machine. If it stays that wide, the report says so next
   to the number.
6. The raw `results.json`, the logs and the report page are published together,
   so that a reader can recompute every number. They are attached to the GitHub
   release of the version the report belongs to.

The report page states the CPU model and count, the memory, whether it ran in a
container, the Ruby and wrk versions, the settings, the CPUs, the warm-up and
measured seconds, and the locked gem versions. It does not know, and the text
published beside it must add:

- the machine model, or the instance type and provider;
- the kernel release (`uname -r`), because the page shows only the name of the
  system;
- whether SMT is on, and the CPU frequency governor
  (`cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor`, when it exists);
- the date, and how the machine was otherwise used.

### What may be claimed

- A figure is always given with the machine and the thread setting it comes from.
- Applications are compared only within one report, never across two reports or
  two machines.
- No claim of the form "N times faster" is made except from a table of a
  published report, with its conditions.
- The numbers of the nightly workflow come from shared GitHub-hosted runners.
  They show a trend over weeks. They are never used in a comparison.
- `slow_upstream` depends on the thread count. A threaded server holds as many
  waiting requests as it has threads (5 by default on Puma, so at most 25 a second
  against a 200 ms upstream: 5 threads divided by 0.2 seconds), and a fiber server holds as many as there are
  connections. A report that shows `slow_upstream` says which thread count was
  used. The default report uses 5, the default of Puma itself, and the report may
  add a second run of this scenario with `--threads 32`, kept as a separate set of
  results and never mixed into the first table.

## Reproduce a run

You need a Linux machine with at least 4 CPUs. The harness uses `taskset`, reads
`/proc`, and does not run on macOS, where Docker is the only way to run it, and
its CPU numbers are then those of the virtual machine of Docker Desktop.

### With Docker

The image holds Ruby 4.0.10, wrk 4.2.0 and the gems of the applications.
It is built from the repository, so use the commit of the report:

```sh
git clone https://github.com/KevinSaison/fuchikoma && cd fuchikoma
git checkout COMMIT                       # the commit named in the report
export BENCH_COMMIT=$(git rev-parse HEAD) # the image has no .git directory
docker compose -f bench/docker/compose.yml run --rm bench \
  --runs 3 --duration 30 --warmup 10 \
  --app-cpus 0 --load-cpus 1 --upstream-cpus 2
```

`results.json` and the logs are written to `bench/results/<date>/` on your
machine. The container shares the CPUs of the host, so `taskset` in the container
pins the host's CPUs. The base image is pinned by tag and not by digest: a rebuild
can change the operating system packages. Gem versions are in `results.json`.

### Without Docker

You need Ruby 3.4 or later, Bundler, a C compiler and the usual headers to build
native gems, `taskset` from util-linux, and [wrk](https://github.com/wg/wrk)
**4.2.0** (build it from the tag, which needs `make`, `perl` and `unzip`):

```sh
git clone --depth 1 --branch 4.2.0 https://github.com/wg/wrk /tmp/wrk
make -C /tmp/wrk -j"$(nproc)"
export WRK=/tmp/wrk/wrk

for app in rails rage roda hanami fuchikoma; do
  BUNDLE_GEMFILE=bench/apps/$app/Gemfile bundle install
done
ruby bench/bin/conform                    # every application, the scenarios it serves
ruby bench/bin/run --runs 3 --duration 30 --warmup 10 \
  --app-cpus 0 --load-cpus 1 --upstream-cpus 2
```

A full default run is 4 applications × 4 scenarios, plus 1 for Fuchikoma, × 3
runs × 40 seconds (warm-up and measure), which is 34 minutes of load, plus the
start of 51 processes. Plan for about 40 minutes.

### The report page

```sh
ruby bench/bin/report bench/results/<date> --output report.html
```

### Check a published report

1. Check out the commit it names and compare the settings in its `results.json`
   with yours: workers, threads, CPUs, warm-up and measured seconds.
2. Compare the `gems` entries with `bundle list` for each application. A
   difference in a transitive gem is a possible cause of a difference.
3. Expect the order of the applications to hold on similar hardware. Do not
   expect the same absolute numbers on another CPU: the report is about a
   machine, and the range over the runs says how much one machine varies.
4. If your results disagree with the report beyond the range, open an issue with
   your `results.json`. That is the purpose of publishing it.

## Known limits

These are in the report page too. They are listed here with what, if anything,
the harness does about them.

- **Coordinated omission.** The load is closed-loop, so a stall delays the next
  request and hides the requests that would have arrived during it. The latencies
  are those wrk measures and are not corrected. The harness has no open-loop
  (fixed arrival rate) mode.
- **One machine.** wrk, the upstream and the application share it. Pinning
  reduces the interference and does not remove it, and the upstream is a single
  Ruby thread that can itself become the limit (see `bench/README.md`).
- **Bodies under load.** wrk counts the status codes. The bodies are verified
  once, before the load.
- **One request mix per scenario.** There is no TLS, no HTTP/2, no request bodies
  and no database. Real applications mostly wait on those.
- **No confidence interval.** Three runs give a median and a range, nothing more.
- **Reading the applications.** One person wrote them. A framework's maintainers
  may know a faster way to write a scenario; the rules above say what they may
  not change: the contract, caching, and the settings that apply to everyone.
- **The figures in `bench/README.md`** (what the upstream can hold) were measured
  on a 2-vCPU development machine to check the harness. They are orders of
  magnitude, not results.

## Changing the methodology

A change to a rule on this page is a commit that edits this file, raises the
methodology version at its top and adds a line to `CHANGELOG.md`. A change that
affects what is measured (a scenario, the load, the settings of the applications)
makes earlier reports not comparable with later ones, and says so. Until the
steering group is in place, the maintainer decides, and the founding period of
RFC 000 applies.
