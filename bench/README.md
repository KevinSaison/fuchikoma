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
