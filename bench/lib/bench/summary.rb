# frozen_string_literal: true

require_relative "load"

module Bench
  # What a results.json says about one application and one scenario, after
  # the runs are put together. Rates, latencies and memory are medians; +rps_min+
  # and +rps_max+ show how far the runs were from each other. +failures+ counts
  # the measurements that ended with an error, +error+ is the first message.
  Row = Data.define(:app, :scenario, :runs, :rps, :rps_min, :rps_max, :p99_ms, :rss_mb, :seconds,
                    :warmup_seconds, :clean, :failures, :error)

  # Turns the measurements of a results.json into rows, one for each application
  # and scenario that was run.
  module Summary
    module_function

    # {"hello" => [Row, ...]}, scenarios in the order of Bench::PROFILES, the
    # fastest application first and the ones that never produced a number last.
    def of(document)
      grouped = document.fetch("results").group_by { |entry| entry.values_at("scenario", "app") }
      rows = grouped.map { |(scenario, app), entries| row(app, scenario, entries) }
      PROFILES.keys.to_h { |scenario| [scenario, order(rows.select { |row| row.scenario == scenario })] }
              .reject { |_, list| list.empty? }
    end

    # The middle of the sorted values. With an even count it is the upper one,
    # as in the summary that bin/run prints. Nil when there is no value.
    def median(values)
      values.sort[values.size / 2]
    end

    def order(rows)
      rows.sort_by { |row| [row.rps ? 0 : 1, -row.rps.to_f, row.app] }
    end

    def row(app, scenario, entries)
      done, failed = entries.partition { |entry| entry.key?("requests_per_second") }
      error = failed.first&.fetch("error", nil)
      Row.new(app:, scenario:, failures: failed.size, error:, **rates(done), **others(done))
    end

    def rates(done)
      values = done.map { |entry| entry["requests_per_second"] }
      { runs: done.size, rps: median(values), rps_min: values.min, rps_max: values.max }
    end

    def others(done)
      { p99_ms: scaled(done.map { |entry| entry.dig("latency_us", "p99") }, 1_000.0),
        rss_mb: scaled(done.map { |entry| entry["rss_kb"] }, 1_024.0),
        seconds: median(done.filter_map { |entry| entry["seconds"] }),
        warmup_seconds: median(done.filter_map { |entry| entry["warmup_seconds"] }),
        clean: done.all? { |entry| entry["clean"] } }
    end

    def scaled(values, divisor)
      middle = median(values.compact)
      middle && (middle / divisor)
    end
  end
end
