# frozen_string_literal: true

require "etc"
require "open3"
require "rbconfig"
require "time"

module Bench
  # What explains a result: when, what code, what machine.
  module Environment
    module_function

    def capture(wrk_version)
      {
        "date" => Time.now.utc.iso8601, "commit" => commit, "ruby" => RUBY_DESCRIPTION, "wrk" => wrk_version,
        "kernel" => RbConfig::CONFIG["host_os"], "cpu_model" => proc_field("/proc/cpuinfo", "model name"),
        "cpu_count" => Etc.nprocessors, "memory_kb" => proc_field("/proc/meminfo", "MemTotal")&.to_i,
        "container" => File.exist?("/.dockerenv")
      }
    end

    # BENCH_COMMIT when set, which is how a container that has no .git learns it.
    def commit
      ENV.fetch("BENCH_COMMIT") do
        sha, status = Open3.capture2("git", "rev-parse", "HEAD", chdir: __dir__, err: File::NULL)
        status.success? ? sha.strip : "unknown"
      end
    rescue SystemCallError
      "unknown"
    end

    def proc_field(path, name)
      File.read(path)[/^#{Regexp.escape(name)}\s*:\s*(.+?)(?: kB)?$/, 1]
    rescue SystemCallError
      nil
    end

    # The gems and versions of a Gemfile.lock, or an empty Hash if there is none.
    def locked_gems(path)
      return {} unless File.exist?(path)

      File.readlines(path).filter_map { |line| line.match(/\A {4}(\S+) \(([^)]+)\)$/)&.captures }.to_h
    end
  end

  # What a run prints: one line for each measurement, then the medians.
  class Console
    def initialize(out) = @out = out

    def result(result)
      label = "#{result["app"]} #{result["scenario"]} run #{result["run"]}"
      return @out.puts("#{label}: FAILED, #{result["error"]}") if result.key?("error")

      latency = result.fetch("latency_us")
      @out.puts format("%<label>s: %<rate>s requests/s, p99 %<p99>.1f ms, %<rss>d MB%<flag>s",
                       label:, rate: result.fetch("requests_per_second").round, p99: latency.fetch("p99") / 1000.0,
                       rss: result.fetch("rss_kb") / 1024, flag: result.fetch("clean") ? "" : ", NOT CLEAN")
    end

    # The median rate of each application and scenario.
    def summary(results, path)
      @out.puts
      measured = results.reject { |result| result.key?("error") }
      measured.group_by { |result| result.values_at("app", "scenario") }.each do |key, runs|
        @out.puts median_line(*key, runs.map { |run| run["requests_per_second"] }.sort)
      end
      @out.puts "results: #{path}"
    end

    private

    def median_line(app, scenario, rates)
      format("%<app>-8s %<scenario>-14s median %<rate>d requests/s over %<count>d run(s)",
             app:, scenario:, rate: rates[rates.size / 2].round, count: rates.size)
    end
  end
end
