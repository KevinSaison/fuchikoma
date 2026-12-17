# frozen_string_literal: true

require "test_helper"
require "json"

# The development image is built in CI. These checks catch the drift that can
# be seen without Docker.
class DevcontainerTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)
  DOCKERFILE = File.read(File.join(ROOT, ".devcontainer/Dockerfile"))
  CONFIG = JSON.parse(File.read(File.join(ROOT, ".devcontainer/devcontainer.json")))

  def test_the_image_uses_the_ruby_version_of_the_repository
    version = File.read(File.join(ROOT, ".ruby-version")).strip

    assert_equal "ruby:#{version}-trixie", DOCKERFILE[/^FROM (\S+)$/, 1]
  end

  def test_the_dev_container_runs_as_the_user_of_the_image
    assert_equal CONFIG.fetch("remoteUser"), DOCKERFILE[/^USER (\S+)$/, 1]
    refute_equal "root", CONFIG.fetch("remoteUser")
  end

  def test_the_dev_container_sets_itself_up_with_bin_setup
    command = CONFIG.fetch("postCreateCommand")

    assert File.executable?(File.join(ROOT, command)), "#{command} is not executable"
  end
end
