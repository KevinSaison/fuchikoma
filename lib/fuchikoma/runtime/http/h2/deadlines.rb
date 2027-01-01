# frozen_string_literal: true

module Fuchikoma
  module Runtime
    module HTTP
      module H2
        # When the fiber that reads has to stop waiting, and what then happens: the
        # preface and each header block have +header_timeout+, each body
        # +body_timeout+, and a connection without a stream +idle_timeout+.
        class Deadlines
          def initialize(limits, guard, streams)
            @limits = limits
            @guard = guard
            @streams = streams
            # When the preface, or a header block, has to be complete.
            @head = now + limits.header_timeout
          end

          # To be called after each frame.
          def follow(frame)
            if @guard.in_header_block?
              @head ||= now + @limits.header_timeout
            elsif frame.type
              @head = nil
            end
          end

          # Seconds to the next of them. Zero or less once one has passed.
          def remaining
            idle = @streams.idle_since
            times = [@head, @streams.deadline, idle && (idle + @limits.idle_timeout)].compact
            time = now
            (times.min || (time + @limits.idle_timeout)) - time
          end

          # Acts on what has passed. False when the connection ends at once. An idle
          # one does not: it says GOAWAY, and is read until the client closes.
          def survive?
            time = now
            if @head&.<=(time)
              @streams.go_away(PROTOCOL_ERROR)
              return false
            end
            @streams.idle_since ? @streams.go_away : @streams.refuse_late(time)
            true
          end

          private

          def now
            Process.clock_gettime(Process::CLOCK_MONOTONIC)
          end
        end
      end
    end
  end
end
