# Benchmarks

The harness that will compare web frameworks. It is a development tool and is not
part of the gem. It needs Ruby 3.4 or later and no other gem.

**It measures nothing yet.** It defines what each application must do and checks
that it does it, because two frameworks can only be compared when they do the
same work. The reference applications, the load generator, the report and the
full methodology come in the next commits.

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
upstream waits 200 ms and gives each answer a new serial. Whether applications
reuse their connections to the upstream, and with what pool size, is not settled
yet. It must be before any result is published.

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

## Reference applications

One application per framework in `bench/apps/`, each with its own `Gemfile`
that pins exact versions: Rails 8.1.4.1 (API only), Rage 1.29.1, Roda 3.110.0
and Hanami 3.0.3. They are not part of the gem and need Ruby 4.0 or 3.4 and
Bundler. `bench/apps/shared.rb` holds what is identical in all four: the JSON
records, the upstream call and the body of a route.

```sh
ruby bench/bin/serve roda                 # production mode on 127.0.0.1:3000
ruby bench/bin/conform                    # all four, every scenario
ruby bench/bin/conform rails rage         # only these
```

`conform` starts the upstream and each application, runs `check` and stops them.
It starts every application twice, because `routes_10k` needs its own process.
The first `bundle install` of each application needs network access.

Settings, the same for everyone (override them with environment variables):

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
- **YJIT is on** for all four, and production mode cannot be changed.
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

## What the upstream can hold

One Ruby thread serves every connection. On a 2-core cloud virtual machine
(Intel Xeon at 2.30 GHz, Ruby 4.0), with the load generator on the same machine
and persistent connections:

| Requests waiting at once | Answers per second | Median latency | 99th percentile |
| ------------------------ | ------------------ | -------------- | --------------- |
| 100                      | 500                | 201 ms         | 207 ms          |
| 1,000                    | 5,003              | 203 ms         | 207 ms          |
| 2,000                    | 9,874              | 205 ms         | 209 ms          |
| 10,000                   | 43,728             | 229 ms         | 246 ms          |

Above about 1,000 waiting requests, the upstream itself starts to add latency,
which a result must not blame on the application. These figures come from one
short run on one machine, made with a throwaway script that is not in this
repository. Measure again with the load generator before relying on them.
