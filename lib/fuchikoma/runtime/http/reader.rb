# frozen_string_literal: true

module Fuchikoma
  module Runtime
    module HTTP
      # Reads lines and runs of bytes from a socket, within the sizes it is
      # given. A line ends with CR LF: a bare CR or LF is refused, as another
      # server in front of this one might not read it the same way.
      class Reader
        BLOCK = 16 * 1024
        private_constant :BLOCK

        def initialize(source)
          @source = source
          @buffer = String.new(encoding: Encoding::BINARY)
          @reads = 0
        end

        # Waits for the start of the next message. Raises EOFError when the
        # client has closed instead.
        def next_message
          @reads = 0
          return unless @buffer.empty?

          # A new String: the old one may have grown to hold a large body, and
          # the connection may now wait for long.
          @buffer = String.new(encoding: Encoding::BINARY)
          # Waiting first: a read holds its block of memory while it waits.
          @source.wait_readable if @source.respond_to?(:wait_readable)
          fill
        end

        # Whether what comes next is +text+. Reads no further than it takes to
        # know.
        def opens_with?(text)
          fill while @buffer.bytesize < text.bytesize && text.start_with?(@buffer)
          @buffer.start_with?(text)
        end

        # What was read and not yet taken.
        def rest
          @buffer.slice!(0, @buffer.bytesize).to_s
        end

        # The next line, without its CR LF. A longer one than +limit+ raises a
        # ParseError with the status +too_long+.
        def line(limit, too_long:)
          take_line(end_of_line(limit, too_long))
        end

        # Exactly +length+ bytes.
        def bytes(length)
          fill while @buffer.bytesize < length
          @buffer.slice!(0, length).to_s
        end

        private

        # Where the next line ends, reading until it does.
        def end_of_line(limit, too_long)
          searched = 0
          loop do
            at = @buffer.index("\n", searched)
            return at if at && at <= limit + 1
            raise ParseError, too_long if at || @buffer.bytesize > limit + 1

            searched = @buffer.bytesize
            fill
          end
        end

        def take_line(at)
          line = @buffer.slice!(0, at + 1).to_s
          raise ParseError, 400 unless line.end_with?("\r\n") && line.index("\r") == line.bytesize - 2

          line.byteslice(0, line.bytesize - 2).to_s
        end

        # A client that sends without pause would never make the fiber wait, so
        # it gives the loop a turn itself after the first read.
        def fill
          sleep(0) if @reads.positive?
          @reads += 1
          @buffer << @source.readpartial(BLOCK)
        end
      end
    end
  end
end
