# frozen_string_literal: true

require "json"
require_relative "report_history"
require_relative "report_setup"
require_relative "report_style"
require_relative "report_text"
require_relative "summary"

module Bench
  # Renders results.json documents as one self-contained HTML page: no script,
  # no font, no image and no request to another site. The newest document is the
  # report; the older ones only make the history table.
  #
  #   Bench::Report.load(["bench/results/20261209T012345Z"]).html # => "<!doctype html>..."
  class Report
    include Html

    # Reads the documents at +paths+. A path is a results.json, or a directory: its *.json files
    # (the results/ directory of the bench-results branch) and the results.json of its
    # subdirectories (bench/results, where every run has a directory).
    def self.load(paths)
      files = paths.flat_map { |path| File.directory?(path) ? in_directory(path) : [path] }
      files = files.uniq.reject { |file| File.basename(file) == "index.json" }
      raise Error, "no results.json found in #{paths.join(", ")}" if files.empty?

      new(files.map { |file| parse(file) })
    end

    def self.in_directory(path)
      Dir.glob([File.join(path, "*.json"), File.join(path, "*", "results.json")])
    end

    def self.parse(file)
      document = JSON.parse(File.read(file))
      raise Error, "#{file} is not a schema 1 results document" unless document.is_a?(Hash) && document["schema"] == 1

      document
    rescue JSON::ParserError, SystemCallError => e
      raise Error, "cannot read #{file}: #{e.message}"
    end

    def initialize(documents)
      @documents = documents.sort_by { |document| document.dig("environment", "date").to_s }
      @latest = @documents.last or raise Error, "no document to report"
      @summary = Summary.of(@latest)
    end

    def html
      body = [header, *@summary.map { |scenario, rows| scenario_section(scenario, rows) }, setup, limits, history]
      "<!doctype html>\n<html lang=\"en\">\n#{head}<body>\n<main>\n#{body.join("\n")}\n</main>\n</body>\n</html>\n"
    end

    private

    def head
      <<~HTML
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'">
        <title>Fuchikoma benchmark results</title>
        <style>#{STYLE}</style>
        </head>
      HTML
    end

    def env = @latest.fetch("environment")

    def header
      "<header>\n<h1>Benchmark results</h1>\n<p class=\"lead\">Measured #{h(env["date"])} at commit " \
        "<code>#{short(env["commit"])}</code>, #{h(runs_text)}. Applications are listed by median requests per " \
        "second, which is an order and not a verdict: read the limits below before comparing.</p>\n</header>"
    end

    def runs_text
      counts = @summary.values.flatten.map(&:runs).select(&:positive?).uniq.sort
      return "no measurement" if counts.empty?
      return "#{counts.first} #{counts.first == 1 ? "run" : "runs"} of each" if counts.one?

      "#{counts.first} to #{counts.last} runs of each"
    end

    def scenario_section(scenario, rows)
      top = rows.filter_map(&:rps).max
      body = rows.map { |row| row_html(row, top) }.join("\n")
      section(scenario, "<p>#{h(SCENARIOS.fetch(scenario, ""))}</p>\n<div class=\"scroll\"><table>\n#{COLUMNS}\n" \
                        "<tbody>\n#{body}\n</tbody></table></div>")
    end

    def row_html(row, top)
      return failed_row(row) unless row.rps

      "<tr><th scope=\"row\">#{h(row.app)}#{notes(row)}</th>#{cells(row, top)}</tr>"
    end

    def cells(row, top)
      width = (row.rps / top * 100).round(1)
      numbers = [number(row.rps), nil, spread(row), "#{number(row.p99_ms, 1)} ms", "#{number(row.rss_mb)} MB", row.runs]
      bar = "<td class=\"bar\"><span style=\"width: #{width}%\"></span></td>"
      numbers.map { |text| text ? "<td class=\"n\">#{text}</td>" : bar }.join
    end

    def spread(row) = row.runs == 1 ? "single run" : "#{number(row.rps_min)} to #{number(row.rps_max)}"

    def notes(row)
      text = []
      text << "errors counted by wrk" unless row.clean
      text << "#{row.failures} failed: #{row.error}" unless row.failures.zero?
      text.map { |note| %(<br><span class="warn">#{h(note)}</span>) }.join
    end

    def failed_row(row)
      "<tr><th scope=\"row\">#{h(row.app)}</th><td colspan=\"6\"><span class=\"warn\">no result: " \
        "#{h(row.error)}</span></td></tr>"
    end

    def setup = Setup.new(@latest, @summary.values.flatten.find(&:rps)).html

    def limits
      texts = @summary.values.flatten.any? { |row| row.app == "fuchikoma" } ? [FUCHIKOMA_LIMIT, *LIMITS] : LIMITS
      items = texts.map { |text| "<li>#{h(text)}</li>" }.join("\n")
      section("What these figures do not tell you", "<ul>\n#{items}\n</ul>")
    end

    def history = History.new(@documents, @summary.transform_values { |rows| rows.map(&:app) }).html
  end
end
