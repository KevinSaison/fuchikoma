-- wrk script for the four scenarios of bench/README.md.
-- Usage: wrk -t2 -c64 -d30s -s bench/load/load.lua URL -- SCENARIO
-- The last line printed is "BENCH_JSON {...}", which bench/lib/bench/load.rb reads.

local scenario
local thread_id = 0
local counter = 0
local request_hello

local PREFIXES = { "a", "b", "c", "d", "e", "f", "g", "h", "i", "j" }

-- Every thread gets its own seed, so a run asks for the same paths each time.
function setup(thread)
  counter = counter + 1
  thread:set("thread_id", counter)
end

function init(args)
  scenario = args[1]
  math.randomseed(thread_id)
  if scenario == "hello" then
    request_hello = wrk.format("GET", "/hello")
  elseif scenario ~= "json" and scenario ~= "slow_upstream" and scenario ~= "routes_10k" then
    error("unknown scenario: " .. tostring(scenario))
  end
end

function request()
  if scenario == "hello" then
    return request_hello
  elseif scenario == "json" then
    return wrk.format("GET", "/json/" .. math.random(1, 1000000))
  elseif scenario == "slow_upstream" then
    return wrk.format("GET", "/slow/" .. math.random(1, 1000000))
  end
  local path = ""
  for _ = 1, 4 do
    path = path .. "/" .. PREFIXES[math.random(1, 10)] .. "/" .. math.random(1, 999999)
  end
  return wrk.format("GET", path)
end

function done(summary, latency, _)
  local errors = summary.errors
  io.write(string.format(
    'BENCH_JSON {"duration_us":%d,"requests":%d,"bytes":%d,' ..
    '"errors":{"connect":%d,"read":%d,"write":%d,"status":%d,"timeout":%d},' ..
    '"latency_us":{"min":%d,"mean":%.1f,"stdev":%.1f,"max":%d,"p50":%d,"p90":%d,"p99":%d,"p999":%d}}\n',
    summary.duration, summary.requests, summary.bytes,
    errors.connect, errors.read, errors.write, errors.status, errors.timeout,
    latency.min, latency.mean, latency.stdev, latency.max,
    latency:percentile(50), latency:percentile(90), latency:percentile(99), latency:percentile(99.9)))
end
