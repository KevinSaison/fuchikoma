# frozen_string_literal: true

module Fuchikoma
  module Runtime
    module HTTP
      module H2
        # Rewrites the client's SETTINGS so that the server does not pay for them.
        # The library does its work once for each entry, every stream included for
        # INITIAL_WINDOW_SIZE, so only the last value of each setting RFC 9113
        # defines is kept. Also taken out: MAX_HEADER_LIST_SIZE, which http-2 1.3.2
        # applies to what it receives, and a HEADER_TABLE_SIZE above the default,
        # which would let the table the server keeps grow.
        module ClientSettings
          HEADER_TABLE_SIZE = 1
          MAX_HEADER_LIST_SIZE = 6
          DEFAULT_TABLE_SIZE = 4_096
          KNOWN = (1..6)
          private_constant :HEADER_TABLE_SIZE, :MAX_HEADER_LIST_SIZE, :DEFAULT_TABLE_SIZE, :KNOWN

          class << self
            # The frame to hand to the library in place of +frame+.
            def filter(frame)
              return frame unless settings?(frame)

              payload = kept(frame.payload)
              payload == frame.payload ? frame : rewrite(frame, payload)
            end

            private

            # A malformed one is left as it is, for the library to refuse.
            def settings?(frame)
              frame.type == SETTINGS && !frame.flags.anybits?(ACK) && (frame.size % 6).zero?
            end

            # The entries to keep, each setting once.
            def kept(payload)
              # @type var last: Hash[Integer, String]
              last = {}
              payload.unpack("a6" * (payload.bytesize / 6)).each { |entry| remember(last, entry.to_s) }
              last.values.join.b
            end

            def remember(last, entry)
              id = entry.unpack1("n").to_i
              last[id] = entry if KNOWN.cover?(id) && !costly?(id, entry)
            end

            def costly?(id, entry)
              value = entry.unpack1("x2N").to_i
              id == MAX_HEADER_LIST_SIZE || (id == HEADER_TABLE_SIZE && value > DEFAULT_TABLE_SIZE)
            end

            def rewrite(frame, payload)
              header = [0, payload.bytesize, SETTINGS, frame.flags, frame.stream].pack("CnCCN")
              frame.with(bytes: header + payload)
            end
          end
        end
      end
    end
  end
end
