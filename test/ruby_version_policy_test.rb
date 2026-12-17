# frozen_string_literal: true

require "test_helper"
require "yaml"

# ADR 001: the files that name a Ruby version must agree.
class RubyVersionPolicyTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)
  DEVELOPMENT = Gem::Version.new(File.read(File.join(ROOT, ".ruby-version")).strip)

  def self.yaml(path) = YAML.load_file(File.join(ROOT, path))

  MATRIX = yaml(".github/workflows/ci.yml").dig("jobs", "test", "strategy", "matrix", "ruby")
  FLOOR = MATRIX.min_by { |version| Gem::Version.new(version) }

  def test_the_gemspec_floor_is_the_oldest_tested_branch_without_an_upper_bound
    gemspec = Gem::Specification.load(File.join(ROOT, "fuchikoma.gemspec"))

    assert_equal Gem::Requirement.new(">= #{FLOOR}"), gemspec.required_ruby_version
  end

  def test_rubocop_and_bin_setup_use_the_floor
    assert_equal FLOOR, self.class.yaml(".rubocop.yml").dig("AllCops", "TargetRubyVersion").to_s
    assert_includes File.read(File.join(ROOT, "bin/setup")), %(RUBY_VERSION >= "#{FLOOR}")
  end

  def test_the_development_version_belongs_to_the_newest_tested_branch
    newest = MATRIX.max_by { |version| Gem::Version.new(version) }

    assert_equal newest, DEVELOPMENT.segments.first(2).join(".")
  end

  def test_the_release_workflow_runs_on_the_development_branch
    jobs = self.class.yaml(".github/workflows/release.yml").fetch("jobs")
    versions = jobs.values.flat_map { |job| job.fetch("steps") }.filter_map { |step| step.dig("with", "ruby-version") }

    assert_equal [DEVELOPMENT.segments.first(2).join(".")], versions.uniq
  end
end
