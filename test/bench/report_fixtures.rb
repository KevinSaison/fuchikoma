# frozen_string_literal: true

require "json"

# Results documents as bin/run writes them, small enough to read in a test.
module ReportFixtures
  APPS = { "rage" => 14_000.0, "roda" => 12_000.0 }.freeze
  CPU = "Test CPU"
  SETTINGS = { "workers" => 1, "threads" => 5, "yjit" => true, "cpus" => { "app" => "0" },
               "profiles" => { "hello" => { "connections" => 64 } } }.freeze

  def measurements(scale)
    APPS.flat_map do |app, rate|
      [1, 2, 3].map do |run|
        { "app" => app, "scenario" => "hello", "run" => run, "requests_per_second" => (rate * scale) + run,
          "clean" => true, "seconds" => 30.0, "warmup_seconds" => 10, "latency_us" => { "p99" => 9_300 },
          "rss_kb" => 204_800 }
      end
    end
  end

  def document(date: "2026-12-09T01:23:45Z", cpu: CPU, scale: 1.0, extra: [], environment: {})
    { "schema" => 1, "settings" => JSON.parse(JSON.generate(SETTINGS)),
      "environment" => { "date" => date, "commit" => "abcdef0123456789", "cpu_model" => cpu, "cpu_count" => 4,
                         "memory_kb" => 16 * 1_048_576, "kernel" => "linux", "container" => true,
                         "ruby" => "ruby 4.0.10", "wrk" => "wrk 4.2.0" }.merge(environment),
      "gems" => { "roda" => { "roda" => "3.110.0", "puma" => "8.1.4", "rack" => "3.2.0" } },
      "results" => measurements(scale) + extra }
  end
end
