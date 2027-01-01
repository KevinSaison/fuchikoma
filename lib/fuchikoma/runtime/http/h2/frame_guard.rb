# frozen_string_literal: true

module Fuchikoma
  module Runtime
    module HTTP
      module H2
        # Cuts what a client sends into frames, and looks at each one before the
        # protocol library does. It bounds what the library does not: the size of a
        # header block on the wire, the frames that carry nothing, and two settings of
        # the client. PRIORITY, which RFC 9113 deprecates, is not passed on.
        class FrameGuard
          def initialize(limits)
            @buffer = String.new(encoding: Encoding::BINARY)
            @block = HeaderBlock.new(limits)
            @idle = IdleFrames.new
            @preface = true
          end

          def <<(bytes)
            @buffer << bytes
            self
          end

          # Whether a header block has started and not ended.
          def in_header_block?
            @block.open?
          end

          # The next Frame to hand to the library, or nil until more bytes come. The
          # preface is given first, as a Frame without a type.
          def next_frame
            return preface if @preface

            loop do
              frame = cut or return
              @block.take(frame)
              @idle.take(frame)
              return ClientSettings.filter(frame) unless frame.type == PRIORITY

              check_priority(frame)
            end
          end

          private

          def preface
            return if @buffer.bytesize < PREFACE.bytesize

            bytes = @buffer.slice!(0, PREFACE.bytesize).to_s
            raise Refusal, PROTOCOL_ERROR unless bytes == PREFACE

            @preface = false
            Frame.new(type: nil, flags: 0, stream: 0, bytes: bytes)
          end

          def cut
            return if @buffer.bytesize < FRAME_HEADER

            size = next_size
            return if @buffer.bytesize < size

            bytes = @buffer.slice!(0, size).to_s
            type, flags, stream = bytes.unpack("x3CCN")
            Frame.new(type: type.to_i, flags: flags.to_i, stream: stream.to_i & 0x7fffffff, bytes: bytes)
          end

          # Bytes of the next frame, header included, as its header announces.
          def next_size
            high, low = @buffer.unpack("Cn")
            length = (high.to_i << 16) | low.to_i
            raise Refusal, FRAME_SIZE_ERROR if length > MAX_FRAME

            FRAME_HEADER + length
          end

          def check_priority(frame)
            raise Refusal, FRAME_SIZE_ERROR unless frame.size == 5

            dependency = frame.payload.unpack1("N").to_i & 0x7fffffff
            raise Refusal, PROTOCOL_ERROR if frame.stream.zero? || frame.stream == dependency
          end
        end
      end
    end
  end
end
