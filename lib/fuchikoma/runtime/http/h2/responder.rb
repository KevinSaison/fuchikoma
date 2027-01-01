# frozen_string_literal: true

module Fuchikoma
  module Runtime
    module HTTP
      module H2
        # Puts a response on its stream, only as fast as the client makes room,
        # so that the library never holds any of it back.
        class Responder
          include Delivery

          def initialize(protocol, output, limits)
            @protocol = protocol
            @output = output
            @limits = limits
          end

          # Sends the response, or resets the stream when the client does not
          # take it within +write_timeout+. True when all of it was sent.
          def call(stream, status, headers, body, head: false)
            fields, content = Response.prepare(status, headers, body, head: head)
            fields = [[":status", status.to_s], *fields]
            within(@limits.write_timeout) { send_all(stream, fields, content) >= content.bytesize }
          rescue Expired
            stream.cancel unless stream.closed?
            false
          end

          private

          def send_all(stream, fields, content)
            return -1 if stream.closed?

            stream.headers(fields.map { |name, value| [name.to_s, value.to_s.b] }, end_stream: content.empty?)
            offset = 0
            offset += send_some(stream, content, offset) while offset < content.bytesize && !stream.closed?
            offset
          end

          # The number of bytes sent, after a wait when there is no room.
          def send_some(stream, content, offset)
            room = [stream.remote_window, @protocol.remote_window, MAX_FRAME].min
            if room <= 0 || @output.full?
              @output.wait
              return 0
            end
            chunk = content.byteslice(offset, room).to_s
            # Taken before: the library writes its frame header into the String.
            size = chunk.bytesize
            stream.data(chunk, end_stream: offset + size >= content.bytesize)
            size
          end
        end
      end
    end
  end
end
