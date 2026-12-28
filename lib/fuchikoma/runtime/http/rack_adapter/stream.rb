# frozen_string_literal: true

module Fuchikoma
  module Runtime
    module HTTP
      class RackAdapter
        # The stream a Rack streaming body is called with: it reads the request
        # body, and keeps what is written. It is closed once the body returns,
        # so that a later write raises instead of being lost.
        class Stream
          # What was written.
          attr_reader :written

          def initialize(input)
            @input = input
            @written = String.new(encoding: Encoding::BINARY)
            @read_closed = @write_closed = false
          end

          def read(...)
            raise IOError, "the stream is closed for reading" if @read_closed

            @input.read(...)
          end

          def write(*parts)
            raise IOError, "the stream is closed for writing" if @write_closed

            parts.sum do |part|
              bytes = part.to_s.b
              @written << bytes
              bytes.bytesize
            end
          end

          def <<(part)
            write(part)
            self
          end

          def flush
            self
          end

          def close_read
            @read_closed = true
            nil
          end

          def close_write
            @write_closed = true
            nil
          end

          def close
            close_read
            close_write
          end

          def closed?
            @read_closed && @write_closed
          end
        end
      end
    end
  end
end
