# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "json"
require "open3"
require "tmpdir"

# The script that puts a nightly results.json on the bench-results branch, run
# against a bare repository on disk. It needs git and jq, as the CI runners have.
class BenchStoreTest < Minitest::Test
  SCRIPT = File.expand_path("../../.github/scripts/store-bench-results.sh", __dir__)
  COMMIT = "a" * 40

  def setup
    skip "needs jq" unless system("jq", "--version", out: File::NULL, err: File::NULL)
    @dir = Dir.mktmpdir
    @remote = File.join(@dir, "remote.git")
    system("git", "init", "--quiet", "--bare", @remote, exception: true)
  end

  def teardown
    FileUtils.remove_entry(@dir) if @dir
  end

  def document(date: "2026-12-09T01:23:45Z", commit: COMMIT, results: [{ "app" => "roda", "scenario" => "hello" }])
    { "schema" => 1, "environment" => { "date" => date, "commit" => commit }, "results" => results }
  end

  # Runs the script in a new empty directory and returns its status and output.
  def store(document)
    file = File.join(@dir, "results-#{rand(1 << 30)}.json")
    File.write(file, JSON.generate(document))
    work = Dir.mktmpdir(nil, @dir)
    env = { "BENCH_REMOTE" => @remote, "GH_TOKEN" => nil }
    output, status = Open3.capture2e(env, SCRIPT, file, chdir: work)
    [status.success?, output]
  end

  def stored
    command = ["git", "--git-dir", @remote, "ls-tree", "-r", "--name-only", "bench-results"]
    IO.popen(command, err: File::NULL, &:read).lines.map(&:chomp)
  end

  def test_stores_each_run_under_its_date_and_commit_and_lists_them
    assert_equal true, store(document).first
    assert_equal true, store(document(date: "2026-12-10T01:23:45Z")).first

    assert_equal %w[README.md index.json results/20261209T012345Z-aaaaaaa.json
                    results/20261210T012345Z-aaaaaaa.json], stored
    index = JSON.parse(IO.popen(["git", "--git-dir", @remote, "show", "bench-results:index.json"], &:read))

    assert_equal %w[20261209T012345Z-aaaaaaa.json 20261210T012345Z-aaaaaaa.json], index["files"]
  end

  def test_refuses_a_run_that_has_an_error_or_no_result
    failed = document(results: [{ "app" => "roda", "scenario" => "hello", "error" => "boom" }])

    [failed, document(results: [])].each do |bad|
      ok, output = store(bad)

      refute ok
      assert_match(/not a complete schema 1/, output)
    end
    assert_empty stored
  end

  def test_refuses_a_commit_that_is_not_a_hash_and_a_run_stored_twice
    refute store(document(commit: "unknown")).first
    assert store(document).first

    ok, output = store(document)

    refute ok
    assert_match(/already stored/, output)
  end
end
