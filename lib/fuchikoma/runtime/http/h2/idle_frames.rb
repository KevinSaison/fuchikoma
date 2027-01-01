# frozen_string_literal: true

module Fuchikoma
  module Runtime
    module HTTP
      module H2
        # Counts the frames that cost the server time and carry nothing: PING,
        # SETTINGS, PRIORITY, empty DATA and types it does not know.
        class IdleFrames
          MAX = 1_000
          # Seconds.
          WINDOW = 10.0
          private_constant :MAX, :WINDOW

          def initialize
            @count = 0
            @since = now
          end

          # Raises Refusal above MAX of them in WINDOW seconds.
          def take(frame)
            return unless idle?(frame)

            restart if now - @since > WINDOW
            raise Refusal, ENHANCE_YOUR_CALM if (@count += 1) > MAX
          end

          private

          def idle?(frame)
            case frame.type
            when DATA then !frame.size.positive? && !frame.flags.anybits?(END_STREAM)
            when PRIORITY, SETTINGS, PING then true
            else frame.type.to_i > CONTINUATION
            end
          end

          def restart
            @count = 0
            @since = now
          end

          def now
            Process.clock_gettime(Process::CLOCK_MONOTONIC)
          end
        end
      end
    end
  end
end
