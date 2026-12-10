# frozen_string_literal: true

require_relative "report_html"
require_relative "summary"

module Bench
  class Report
    # The median rate of every stored run, one table for each scenario.
    class History
      include Html

      NOTE = "Median requests per second of each stored run. A dagger marks a run made on a different CPU model " \
             "or count than the latest one: do not compare it."

      # +documents+ are sorted oldest first, the last one is the reference machine.
      def initialize(documents, apps_by_scenario)
        @documents = documents
        @apps = apps_by_scenario
      end

      def html
        return "" if @documents.size < 2

        tables = @apps.map { |scenario, apps| table(scenario, apps) }
        section("History", "<p>#{NOTE}</p>\n#{tables.join("\n")}")
      end

      private

      def table(scenario, apps)
        head = apps.map { |app| "<th class=\"n\">#{h(app)}</th>" }.join
        body = @documents.map { |document| row(document, scenario, apps) }.join("\n")
        "<h3>#{h(scenario)}</h3>\n<div class=\"scroll\"><table>\n" \
          "<thead><tr><th>Date</th><th>Commit</th>#{head}</tr></thead>\n<tbody>\n#{body}\n</tbody></table></div>"
      end

      def row(document, scenario, apps)
        rates = Summary.of(document).fetch(scenario, []).to_h { |row| [row.app, row.rps] }
        env = document.fetch("environment")
        "<tr><th scope=\"row\">#{h(env["date"])}#{" &dagger;" unless same_machine?(env)}</th>" \
          "<td><code>#{short(env["commit"])}</code></td>#{rate_cells(rates, apps)}</tr>"
      end

      def rate_cells(rates, apps)
        apps.map { |app| "<td class=\"n\">#{rates[app] ? number(rates[app]) : "-"}</td>" }.join
      end

      def same_machine?(other)
        keys = %w[cpu_model cpu_count]
        @documents.last.fetch("environment").values_at(*keys) == other.values_at(*keys)
      end
    end
  end
end
