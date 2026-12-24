# frozen_string_literal: true

require "test_helper"

class RfcIndexTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)
  # The date is empty while an RFC is Proposed.
  ROW = /^\| \[(\d{3})\]\(([^)]+)\) \|[^|]+\| ([^|]+?) \|(?: (\S+))? \|$/

  def test_every_rfc_is_in_the_index
    files = Dir[File.join(ROOT, "rfcs", "[0-9]*.md")].map { |path| File.basename(path) }

    assert_equal files.sort, rows.map { |row| row[1] }.sort
  end

  def test_each_rfc_states_the_status_and_date_of_the_index
    rows.each do |number, file, status, date|
      text = File.read(File.join(ROOT, "rfcs", file), encoding: "UTF-8")

      assert_includes text, "| Status | #{status} |", "RFC #{number}"
      status == "Proposed" ? assert_undecided(number, text, date) : assert_decided(number, text, status, date)
    end
  end

  private

  def assert_undecided(number, text, date)
    assert_nil date, "RFC #{number}"
    assert_includes text, "| Outcome | |", "RFC #{number}"
    assert_includes text, "| Date | |", "RFC #{number}"
  end

  def assert_decided(number, text, status, date)
    refute_nil date, "RFC #{number}"
    assert_includes text, "| Outcome | #{status} |", "RFC #{number}"
    assert_includes text, "| Date | #{date} |", "RFC #{number}"
  end

  def rows
    File.read(File.join(ROOT, "rfcs", "README.md"), encoding: "UTF-8").scan(ROW)
  end
end
