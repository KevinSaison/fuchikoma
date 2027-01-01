# frozen_string_literal: true

module Fuchikoma
  module Runtime
    module HTTP
      module H2
        # Follows the header block being received: a HEADERS frame and the
        # CONTINUATION frames of the same stream, with nothing between them.
        class HeaderBlock
          MAX_CONTINUATIONS = 32
          # Bytes a block may take on the wire above the size allowed for the decoded
          # headers, for padding and priority fields.
          MARGIN = 4_096
          private_constant :MAX_CONTINUATIONS, :MARGIN

          def initialize(limits)
            @max_bytes = limits.max_header_bytes + MARGIN
            # The stream of the block being received, or nil.
            @stream = nil
            @bytes = @continuations = 0
          end

          def open?
            !@stream.nil?
          end

          # Raises Refusal when the frame does not belong here, or makes the block too
          # large.
          def take(frame)
            if open?
              continue(frame)
            elsif frame.type == HEADERS
              start(frame)
            elsif frame.type == CONTINUATION
              raise Refusal, PROTOCOL_ERROR
            else
              return
            end
            measure(frame)
          end

          private

          def start(frame)
            @stream = frame.stream
            @bytes = @continuations = 0
          end

          def continue(frame)
            raise Refusal, PROTOCOL_ERROR unless frame.type == CONTINUATION && frame.stream == @stream
            raise Refusal, ENHANCE_YOUR_CALM if (@continuations += 1) > MAX_CONTINUATIONS
          end

          def measure(frame)
            raise Refusal, ENHANCE_YOUR_CALM if (@bytes += frame.size) > @max_bytes

            @stream = nil if frame.flags.anybits?(END_HEADERS)
          end
        end
      end
    end
  end
end
