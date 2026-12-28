# frozen_string_literal: true

require "test_helper"
require "fuchikoma"

class HttpReaderTest < Minitest::Test
  # Notes what is asked of it.
  class Source
    attr_reader :calls

    def initialize(*chunks)
      @chunks = chunks
      @calls = []
    end

    def wait_readable
      @calls << :wait_readable
    end

    def readpartial(_length)
      @calls << :readpartial
      @chunks.shift or raise EOFError
    end
  end

  Reader = Fuchikoma::Runtime::HTTP::Reader

  def test_it_waits_before_it_reads_the_next_message
    source = Source.new("a\r\n")
    Reader.new(source).next_message

    assert_equal %i[wait_readable readpartial], source.calls
  end

  def test_what_is_already_read_is_the_next_message
    source = Source.new("a\r\nb\r\n")
    reader = Reader.new(source)
    reader.next_message
    reader.line(10, too_long: 400)
    reader.next_message

    assert_equal "b", reader.line(10, too_long: 400)
    assert_equal 1, source.calls.count(:readpartial)
  end
end
