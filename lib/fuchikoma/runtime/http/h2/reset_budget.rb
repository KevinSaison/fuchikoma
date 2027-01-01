# frozen_string_literal: true

module Fuchikoma
  module Runtime
    module HTTP
      module H2
        # Streams given up cost the client next to nothing. Far more of them than of
        # answered requests is an attack (CVE-2023-44487).
        class ResetBudget
          def initialize(limits, answerer)
            @max = limits.max_stream_resets
            @answerer = answerer
            @resets = 0
          end

          # Counts one stream that the client reset, or that was refused above the
          # concurrency limit. Raises Refusal when there are
          # +max_stream_resets+ more of them than of answered requests.
          def spend
            @resets += 1
            raise Refusal, ENHANCE_YOUR_CALM if @resets - @answerer.answered > @max
          end
        end
      end
    end
  end
end
