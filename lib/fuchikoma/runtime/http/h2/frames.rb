# frozen_string_literal: true

module Fuchikoma
  module Runtime
    module HTTP
      module H2
        # A connection that has to be ended, with the HTTP/2 error code that says why.
        class Refusal < StandardError
          attr_reader :code

          def initialize(code)
            super("the HTTP/2 connection is refused (error code #{code})")
            @code = code
          end
        end

        NO_ERROR = 0
        PROTOCOL_ERROR = 1
        FRAME_SIZE_ERROR = 6
        ENHANCE_YOUR_CALM = 11

        DATA = 0
        HEADERS = 1
        PRIORITY = 2
        RST_STREAM = 3
        SETTINGS = 4
        PING = 6
        GOAWAY = 7
        WINDOW_UPDATE = 8
        CONTINUATION = 9

        END_STREAM = 0x1
        ACK = 0x1
        END_HEADERS = 0x4

        # Bytes of the header of a frame.
        FRAME_HEADER = 9
        # The largest frame the server accepts, which it does not raise.
        MAX_FRAME = 16_384

        Frame = Data.define(:type, :flags, :stream, :bytes)

        # One frame: what its header says, and all its bytes.
        class Frame
          def size
            bytes.bytesize - FRAME_HEADER
          end

          def payload
            bytes.byteslice(FRAME_HEADER, size).to_s
          end
        end
      end
    end
  end
end
