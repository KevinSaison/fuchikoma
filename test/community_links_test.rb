# frozen_string_literal: true

require "test_helper"
require "yaml"

# The invitation link to the chat is written in several files. It must be the
# same everywhere, so that replacing it cannot leave an old one behind.
class CommunityLinksTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)
  FILES = ["README.md", "CONTRIBUTING.md", ".github/ISSUE_TEMPLATE/config.yml"].freeze
  CHAT = %r{https://fuchikoma\.zulipchat\.com[\w/-]*}

  def test_every_file_links_to_the_same_chat_invitation
    links = FILES.to_h { |file| [file, File.read(File.join(ROOT, file), encoding: Encoding::UTF_8).scan(CHAT).uniq] }

    assert links.values.none?(&:empty?), "a file has no chat link: #{links}"
    assert_equal 1, links.values.flatten.uniq.size, "the chat links differ: #{links}"
  end
end
