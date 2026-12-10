# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "json"
require "tmpdir"
require_relative "../../bench/lib/bench/report"
require_relative "report_fixtures"

class BenchReportLoadTest < Minitest::Test
  include ReportFixtures

  def write(dir, name, content)
    File.write(File.join(dir, name), content.is_a?(String) ? content : JSON.generate(content))
  end

  def test_load_reads_files_and_directories_and_ignores_the_index
    Dir.mktmpdir do |dir|
      write(dir, "a.json", document(date: "2026-12-08T01:23:45Z"))
      write(dir, "b.json", document(date: "2026-12-09T01:23:45Z"))
      write(dir, "index.json", { "schema" => 1, "files" => %w[a.json b.json] })

      assert_includes Bench::Report.load([dir]).html, "<h2>History</h2>"
      refute_includes Bench::Report.load([File.join(dir, "b.json")]).html, "<h2>History</h2>"
    end
  end

  def test_load_reads_the_results_json_of_each_run_directory
    Dir.mktmpdir do |dir|
      %w[20261208T012345Z 20261209T012345Z].each_with_index do |run, index|
        FileUtils.mkdir_p(File.join(dir, run, "logs"))
        write(File.join(dir, run), "results.json", document(date: "2026-12-0#{8 + index}T01:23:45Z"))
        write(File.join(dir, run, "logs"), "other.json", "{")
      end

      assert_includes Bench::Report.load([dir]).html, "<h2>History</h2>"
    end
  end

  def refusal(path) = assert_raises(Bench::Error) { Bench::Report.load([path]) }.message

  def test_load_refuses_a_file_that_is_not_schema_1_or_not_json
    Dir.mktmpdir do |dir|
      write(dir, "old.json", { "schema" => 2 })
      write(dir, "bad.json", "{")

      assert_match(/not a schema 1/, refusal(File.join(dir, "old.json")))
      assert_match(/cannot read/, refusal(File.join(dir, "bad.json")))
    end
  end

  def test_load_refuses_a_missing_file_and_a_directory_without_results
    Dir.mktmpdir do |dir|
      FileUtils.mkdir(File.join(dir, "empty"))

      assert_match(/cannot read/, refusal(File.join(dir, "none.json")))
      assert_match(/no results.json/, refusal(File.join(dir, "empty")))
    end
  end
end
