# frozen_string_literal: true

require_relative "report_html"

module Bench
  class Report
    # The machine, the load settings and the gem versions behind the figures.
    class Setup
      include Html

      # The gems that name the versions being compared, by application.
      KEY_GEMS = {
        "rails" => %w[rails puma], "rage" => %w[rage-rb iodine], "roda" => %w[roda puma],
        "hanami" => %w[hanami hanami-router hanami-action puma], "fuchikoma" => %w[fuchikoma io-event]
      }.freeze

      # +measured+ is a Row that has a result, for the durations, or nil.
      def initialize(document, measured)
        @document = document
        @measured = measured
      end

      def html
        [section("Setup", "<dl>\n#{definitions(machine)}\n</dl>\n<h3>Load</h3>\n<dl>\n#{definitions(load)}\n</dl>"),
         section("Versions", versions)].join("\n")
      end

      private

      def env = @document.fetch("environment")

      def settings = @document.fetch("settings", {})

      def machine
        { "CPU" => "#{env["cpu_model"]}, #{env["cpu_count"]} CPUs", "Memory" => memory, "Kernel" => env["kernel"],
          "Container" => env["container"] ? "yes" : "no", "Ruby" => env["ruby"], "Load generator" => env["wrk"] }
      end

      def memory = env["memory_kb"] ? "#{number(env["memory_kb"] / 1_048_576.0, 1)} GB" : nil

      def load
        { "Workers" => settings["workers"], "Threads per worker (Puma)" => settings["threads"],
          "YJIT" => settings["yjit"] ? "on" : "off", "Pinned to CPUs" => pinning,
          "Measured for" => seconds(@measured&.seconds), "Warm-up" => seconds(@measured&.warmup_seconds),
          "Connections" => connections }
      end

      def pinning
        cpus = settings["cpus"]
        cpus.nil? || cpus.empty? ? "not pinned" : cpus.map { |role, list| "#{role} on #{list}" }.join(", ")
      end

      def seconds(value)
        return nil unless value

        "#{number(value, (value % 1).zero? ? 0 : 1)} s"
      end

      def connections
        settings["profiles"]&.map { |name, profile| "#{name}: #{profile["connections"]}" }&.join(", ")
      end

      def definitions(facts)
        facts.map { |term, value| "<dt>#{h(term)}</dt><dd>#{h(value.nil? ? "not recorded" : value)}</dd>" }.join("\n")
      end

      def versions
        items = @document.fetch("gems", {}).map { |app, locked| "<li>#{gem_line(app, locked)}</li>" }
        "<ul>\n#{items.join("\n")}\n</ul>"
      end

      def gem_line(app, locked)
        key = KEY_GEMS.fetch(app, []).filter_map { |name| "#{name} #{locked[name]}" if locked[name] }
        all = locked.map { |name, version| "#{name} #{version}" }.join(", ")
        "<strong>#{h(app)}</strong>: #{h(key.join(", "))}<details><summary>all #{locked.size} gems</summary>" \
          "#{h(all)}</details>"
      end
    end
  end
end
