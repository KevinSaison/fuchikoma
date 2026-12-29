# Benchmarks

The harness that compares web frameworks. It is a development tool and is not
part of the gem. It needs Ruby 3.4 or later, [wrk](https://github.com/wg/wrk)
4.2.0 and Linux. The reference applications need Bundler as well.

**It has produced no published report yet.** It defines what each application
must do, checks that it does it, starts each one, loads it, runs every night and
renders a page. How it measures, the rules a published report must follow and how
to reproduce one are in [METHODOLOGY.md](METHODOLOGY.md). Figures measured on a
development machine, such as the upstream capacity below, are for checking the
harness, not for comparing frameworks.

## Scenarios

Every request is a `GET`. Responses are not compressed. An unknown path answers
`404`. An application builds each response when it is asked for: it does not
cache bodies or upstream answers.

| Scenario        | Request                           | `200` response                                          |
| --------------- | --------------------------------- | ------------------------------------------------------- |
| `hello`         | `/hello`                          | `text/plain`: `Hello, World!`                           |
| `json`          | `/json/:seed`                     | `application/json`: 20 items built from the seed        |
| `slow_upstream` | `/slow/:id`                       | `application/json`: the upstream's body for that id     |
| `routes_10k`    | `/a/:p1/b/:p2/c/:p3/d/:p4` etc.   | `text/plain`: `abcd-` then the four values, `-` between |

**`json`.** The body is `{"items": [...]}`. For `seed` 5, the first item is
`{"id": 5, "name": "item-5", "active": false, "price_cents": 500}`, and the next
nineteen have the ids 6 to 24. `active` is true for even ids.

**`slow_upstream`.** The application reads the upstream address from the
`UPSTREAM_URL` environment variable, calls `GET /delay/:id` there for every
request and returns the JSON it received, `{"id": ":id", "serial": n}`. The
upstream waits 200 ms and gives each answer a new serial. Every application opens
a new connection for each call and none uses a pool: see
[METHODOLOGY.md](METHODOLOGY.md) for why, and for what that does not measure.

**`routes_10k`.** The route shape of [r10k](https://github.com/jeremyevans/r10k):
four levels, each with the ten prefixes `a` to `j` followed by a parameter.
`Bench::Routes.new.patterns` lists the 10,000 patterns. Unlike r10k, which calls
the application in the same process, the requests here go over HTTP, so the
results are not comparable with r10k's.

An application declares the 10,000 routes, one for each pattern, only when the
`BENCH_SCENARIO` environment variable is `routes_10k`, so that they do not weigh
on the other three scenarios.

## Check an application

Start the upstream, then the application with
`UPSTREAM_URL=http://127.0.0.1:9393`, then run the check:

```sh
ruby bench/bin/upstream    # port 9393 on 127.0.0.1
ruby bench/bin/check http://127.0.0.1:3000 hello json slow_upstream
# Restart the application with BENCH_SCENARIO=routes_10k, then:
ruby bench/bin/check http://127.0.0.1:3000 routes_10k
```

It exits with status 0 only if every selected scenario passes. `routes_10k`
requests all 10,000 routes, one after the other. Set `UPSTREAM_URL` for the
check too if the upstream is elsewhere. The check calls the upstream itself, so
nothing else should be using it at that moment.

The check sees only responses. It cannot tell that 10,000 routes are declared
rather than one pattern that matches them all, or that a `hello` or `json` body
is cached. Reading the application's code is what enforces those two rules.

## Applications

One application per framework in `bench/apps/`, each with its own `Gemfile`.
The four reference applications pin exact versions: Rails 8.1.4.1 (API only),
Rage 1.29.1, Roda 3.110.0 and Hanami 3.0.3. They are not part of the gem and
need Ruby 4.0 or 3.4 and Bundler. `bench/apps/shared.rb` holds what is identical
in all four: the JSON records, the upstream call and the body of a route.

The fifth, `bench/apps/fuchikoma`, runs the Fuchikoma of the working tree and
serves `hello` only. `bin/conform` and `bin/run` skip the other scenarios for
it. What its figure does not tell is in
[METHODOLOGY.md](METHODOLOGY.md#what-the-fuchikoma-figure-is-and-is-not).

```sh
ruby bench/bin/serve roda                 # production mode on 127.0.0.1:3000
ruby bench/bin/conform                    # all five, the scenarios they serve
ruby bench/bin/conform rails rage         # only these
```

`conform` starts the upstream and each application, runs `check` and stops them.
It starts every application twice, because `routes_10k` needs its own process.
The first `bundle install` of each application needs network access.

Settings (override them with environment variables):

| Variable        | Default     | Meaning                                         |
| --------------- | ----------- | ----------------------------------------------- |
| `BENCH_HOST`    | `127.0.0.1` | Address to bind                                 |
| `PORT`          | `3000`      | Port                                            |
| `BENCH_WORKERS` | `1`         | Processes; one means a single process           |
| `BENCH_THREADS` | `5`         | Threads per process, on Puma. Rage runs fibers  |
| `UPSTREAM_URL`  | `http://127.0.0.1:9393` | The slow upstream                   |

Choices made, each of which can be argued with:

- **Servers.** Rails, Roda and Hanami run on Puma 8.1.4 with the same
  `bench/apps/puma.rb`. Rage runs on its own server, Iodine, which is what its
  documentation does.
- **YJIT is on** for all of them, and production mode cannot be changed.
- **Logging** is at `warn`, so nothing is written per request. Rails still logs
  a stack trace for each unknown path, which only the check requests.
- **Upstream calls** open a new connection each time, with `Net::HTTP`, in all
  four. Rage's fiber scheduler makes that call yield; on Puma it holds a thread.
  That difference is the point of the scenario, and thread counts matter to it.
- **Rails** loads only Action Pack and its railtie: no database, no views.
- **Routes** are declared by each framework's own means: Rails and Hanami one
  route per pattern, Rage the same, Roda a tree of 10 branches per level, which is
  how r10k writes it for Roda. The 10,000 routes exist only when
  `BENCH_SCENARIO=routes_10k`.

Not done yet: the versions are what the gem index served on 9 December 2026, and
nobody but the author has read these applications. Anyone who thinks one is
written unfairly against its framework should open an issue.

## Load generator

`bench/bin/load` runs wrk against an application that is already running and
already passes the check, and prints one JSON document:

```sh
ruby bench/bin/load http://127.0.0.1:3000 hello --duration 30 --warmup 10 --cpus 1
```

It runs wrk twice: first for `--warmup` seconds, whose result is thrown away,
then for `--duration` seconds. wrk comes from the `WRK` environment variable or
the `PATH`. `--cpus` pins wrk with `taskset -c`. The script is
`bench/load/load.lua`.

wrk keeps its connections open for the whole run and sends the next request when
the previous answer arrives (a closed loop). Requests per scenario:

| Scenario        | Connections | wrk threads | Paths                                           |
| --------------- | ----------- | ----------- | ----------------------------------------------- |
| `hello`         | 64          | 2           | `/hello`                                        |
| `json`          | 64          | 2           | `/json/:seed`, seed drawn from 1 to 1,000,000   |
| `slow_upstream` | 1,000       | 2           | `/slow/:id`, id drawn from 1 to 1,000,000       |
| `routes_10k`    | 64          | 2           | four levels, prefix a to j, values 1 to 999,999 |

Each wrk thread has its own fixed seed, so two runs ask for the same paths.

The document holds the requests, bytes and requests per second; the latency
minimum, mean, standard deviation, maximum and the 50th, 90th, 99th and 99.9th
percentiles in microseconds; and the wrk error counters (`connect`, `read`,
`write`, `status`, `timeout`). `clean` is true only when every counter is zero
and at least one request was answered. `status` counts the answers with a status
of 400 or more, which is how wrk counts them: a `3xx` is not counted, and the
check, which runs first, is what verifies that the answers are `200`. The command
exits with status 1 if wrk fails.

What this does not tell you:

- **Coordinated omission.** In a closed loop a slow answer delays the next
  request, so a stall hides the requests that would have been sent during it.
  wrk reports latency as it saw it, not corrected. Read the percentiles as the
  latency under this load, not as what a user with a fixed arrival rate would see.
- **Short runs.** If the duration is not much longer than the slowest answer,
  the slowest requests are still waiting when wrk stops and are not counted.
- **Shared CPUs.** wrk, the upstream and the application compete for the CPUs
  unless they are pinned. Pin them on a machine with enough cores.
- **Bodies.** wrk counts answers by status code. The check verifies bodies
  once, before the load, not during it.
- **Threads decide `slow_upstream`.** With 5 threads Puma can hold only 5 of the
  1,000 waiting requests, so it can answer about 25 a second against a 200 ms
  upstream, and a fiber server answers thousands. That is the property the
  scenario shows, and it depends on the thread count. The setting used for a
  published result will be stated with it.

## Run everything

`bench/bin/run` starts the upstream, then for every application and scenario a
new application process, checks it, warms it up, measures it and stops it:

```sh
ruby bench/bin/run --runs 3 --duration 30 --warmup 10 \
  --app-cpus 0 --load-cpus 1 --upstream-cpus 2
ruby bench/bin/run roda rage --scenarios hello,json --runs 1 --duration 5 --warmup 2
```

Options: `--runs`, `--duration`, `--warmup`, `--timeout`, `--scenarios`,
`--workers`, `--threads`, `--app-cpus`, `--load-cpus`, `--upstream-cpus` and
`--output` (default `bench/results/<UTC date>`). Names of applications select
only those. The measurements go round all applications before they start
again, so that a machine that drifts does not favour one. An application that
does not pass the check, or whose measurement fails, is recorded with an
`error` and not measured again for that scenario. The exit status is 1 if any
failed. Resident memory is read from `/proc` for the application and its child
processes right after the measurement.

The output directory holds `results.json`, rewritten after every measurement,
and `logs/` with the output of every process. `results.json` holds the
environment (date, commit, Ruby, wrk, kernel, CPU model and count, memory,
whether it ran in a container), the settings, the locked version of every gem
of each application (from its `Gemfile.lock`) and one entry per measurement.
`bench/results/` is not tracked by git.

## Docker

`bench/docker/` builds an image with Ruby 4.0.10, wrk 4.2.0 and the gems of the
applications, with the sources of Fuchikoma. The arguments after `bench` are the
options of `bin/run`:

```sh
BENCH_COMMIT=$(git rev-parse HEAD) docker compose -f bench/docker/compose.yml \
  run --rm bench --runs 3 --app-cpus 0 --load-cpus 1 --upstream-cpus 2
```

Results are written to `bench/results/` on the host. The image has no `.git`
directory, hence `BENCH_COMMIT`. The container runs everything on loopback, so
no network is measured, and its CPU pinning is that of the host's CPU numbers.
The base image is pinned by tag and not by digest.

The files were checked with `docker compose config`. The image build and a run
inside the container were **not** executed by their author, who had no Docker
daemon; run one before relying on them.

## Report page

`bench/bin/report` renders results as one static HTML page:

```sh
ruby bench/bin/report bench/results/20261209T012345Z            # a run, writes bench/results/report.html
ruby bench/bin/report bench/results                            # every run in that directory
ruby bench/bin/report --output page.html results/*.json         # several runs
```

An argument is a `results.json`, or a directory, in which case every `*.json`
file of it and the `results.json` of each of its subdirectories are read
(`index.json` is skipped), so `bench/results` gives the history of your local
runs. The newest document, by
`environment.date`, is the report. With two or more documents the page adds a
History section, one table per scenario with the median requests per second of
each run. A run made on another CPU model or CPU count than the newest one is
marked with a dagger, because it cannot be compared.

For each scenario the page lists the applications by median requests per second
with the range over the runs, the median 99th percentile latency and the median
resident memory. It then states the machine (CPU, memory, kernel, container,
Ruby, wrk), the load (workers, threads, YJIT, CPU pinning, measured and warm-up
seconds, connections), the locked versions of the gems and the limits of the
method. A fact that the document does not hold is shown as "not recorded".
Documents written before `warmup_seconds` existed do not state the warm-up.

The page has no script and loads nothing from another site: styles are inline,
and a Content-Security-Policy forbids anything else. Every value taken from the
document is escaped. To render the stored history:

```sh
git fetch origin bench-results
git worktree add ../bench-results origin/bench-results
ruby bench/bin/report ../bench-results/results --output history.html
```

Where the page is published is not decided yet. The nightly run renders its
own page into the `bench-results` artifact as `report.html`.

## Nightly run

The `Bench` workflow (`.github/workflows/bench.yml`) builds the Docker image
and runs `bench/bin/run` every night at 01:23 UTC with 3 runs, 30 seconds of
measure and 10 of warm-up, the application, wrk and the upstream pinned to
three different CPUs. It can also be started by hand from the Actions tab, with
other values; a manual run stores nothing unless "store" is ticked.

Each run's `results.json` and logs are kept as the `bench-results` workflow
artifact for 90 days. A run that completed without any error is also added to
the `bench-results` branch, where the history stays:

- `results/<UTC date>-<commit>.json`, for example `20261209T012345Z-bf7b904.json`;
- `index.json`, `{"schema": 1, "files": [...]}`, the names of those files,
  oldest first;
- a `README.md`.

A run that fails, or has any measurement with an `error`, is not stored, and
the workflow shows as failed. `.github/scripts/store-bench-results.sh` does the
storing and refuses a document that is not a complete schema 1 one.

Be careful with what these figures mean:

- The machine is a shared GitHub-hosted runner. Its neighbours, its CPU model
  and its clock vary from night to night, and `results.json` records the CPU
  model and count but cannot record the load of the host. A change of a few
  percent from one night to the next is noise. Use the history to see trends.
- They are not the published comparison. That one is made on a machine whose
  hardware is stated with the report.
- The workflow was validated by reading it and by running the storing script
  against a local repository. It has not run on GitHub yet: the first scheduled
  or manual run is its first real test.
- GitHub disables scheduled workflows in a repository that has had no activity
  for 60 days.

## What the upstream can hold

One Ruby thread serves every connection. Measured with wrk, persistent
connections, 8 seconds, on a 2-vCPU cloud machine (Intel Xeon at 2.10 GHz,
Ruby 4.0), with the upstream on one CPU and wrk on the other:

| Requests waiting at once | Answers per second | Median latency | 99th percentile |
| ------------------------ | ------------------ | -------------- | --------------- |
| 100                      | about 485          | 201 ms         | not kept        |
| 1,000                    | about 4,800        | 203 ms         | 211 to 217 ms   |
| 2,000                    | about 9,450        | not kept       | about 215 ms    |
| 10,000                   | about 41,500       | 226 ms         | 310 to 330 ms   |

Opening a new connection for each request gave nearly the same figures. Above
about 1,000 waiting requests the upstream itself starts to add latency, which a
result must not blame on the application. These are a few short runs on one
machine, so they are orders of magnitude: measure again on the machine you use.
