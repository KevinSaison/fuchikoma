# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "json"
require "open3"
require "tmpdir"
require_relative "../../bench/lib/bench/report"
require_relative "report_fixtures"

class BenchReportTest < Minitest::Test
  include ReportFixtures

  def page(*documents) = Bench::Report.new(documents).html

  def test_the_page_names_the_commit_the_hardware_and_the_numbers
    html = page(document)

    assert_includes html, "<code>abcdef0</code>"
    assert_includes html, "Test CPU, 4 CPUs"
    assert_includes html, "16.0 GB"
    assert_includes html, "3 runs of each"
    assert_includes html, "14,002"
    assert_includes html, "9.3 ms"
    assert_includes html, "200 MB"
    assert_includes html, "roda 3.110.0, puma 8.1.4"
    assert_includes html, "all 3 gems"
  end

  def test_the_page_is_self_contained
    html = page(document)

    refute_match(/<script|src=|href=|@import|url\(|https?:/i, html)
    assert_includes html, "default-src 'none'"
  end

  def test_everything_that_comes_from_the_results_is_escaped
    hostile = { "app" => "<b>x</b>", "scenario" => "hello", "run" => 1, "error" => "<script>alert(1)</script>" }
    html = page(document(extra: [hostile], environment: { "cpu_model" => "<i>cpu</i>", "ruby" => "\"quoted\"" }))

    refute_includes html, "<script>alert"
    refute_includes html, "<b>x</b>"
    refute_includes html, "<i>cpu</i>"
    assert_includes html, "&lt;script&gt;alert(1)&lt;/script&gt;"
    assert_includes html, "&quot;quoted&quot;"
  end

  def test_a_failed_application_is_listed_with_its_error
    failed = { "app" => "hanami", "scenario" => "hello", "run" => 1, "error" => "did not start" }

    assert_includes page(document(extra: [failed])), "no result: did not start"
  end

  def test_missing_facts_are_said_to_be_missing
    old = document
    old["settings"].delete("profiles")
    old["results"].each { |entry| entry.delete("warmup_seconds") }
    old["environment"].delete("memory_kb")

    assert_equal 3, page(old).scan("not recorded").size
  end

  def test_the_limits_are_always_stated
    assert_includes page(document), "coordinated omission"
    assert_includes page(document), "slow_upstream depends on the thread count"
  end

  def test_a_report_that_measured_fuchikoma_says_what_its_figure_is_not
    entry = { "app" => "fuchikoma", "scenario" => "hello", "run" => 1, "error" => "did not start" }

    refute_includes page(document), "no router"
    assert_includes page(document(extra: [entry])), "no router"
  end

  def test_history_needs_two_runs_and_marks_other_machines
    assert_nil page(document)["History"]

    html = page(document, document(date: "2026-12-10T01:23:45Z"), document(date: "2026-12-08T01:23:45Z", cpu: "Other"))

    assert_includes html, "<h2>History</h2>"
    assert_equal 1, html.scan("&dagger;</th>").size
    assert_match(/2026-12-08T01:23:45Z &dagger;/, html)
  end

  def test_the_newest_document_is_the_report_whatever_the_order
    html = page(document(date: "2026-12-10T01:23:45Z", scale: 2.0), document(date: "2026-12-09T01:23:45Z"))

    assert_includes html, "Measured 2026-12-10T01:23:45Z"
    assert_includes html, "28,002"
  end

  def test_the_command_writes_the_page
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "results.json"), JSON.generate(document))
      output = File.join(dir, "out.html")
      stdout, status = Open3.capture2e(RbConfig.ruby, File.expand_path("../../bench/bin/report", __dir__),
                                       dir, "--output", output)

      assert_predicate status, :success?, stdout
      assert_includes File.read(output), "<h1>Benchmark results</h1>"
      assert_includes stdout, "wrote #{output}"
    end
  end
end
