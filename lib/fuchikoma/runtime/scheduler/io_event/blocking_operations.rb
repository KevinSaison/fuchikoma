# frozen_string_literal: true

module Fuchikoma
  module Runtime
    module Scheduler
      class IOEvent
        # The hook for operations that would block the loop, such as a large
        # Zlib.deflate. It exists only where io-event builds its worker pool.
        module BlockingOperations
          def blocking_operation_wait(operation)
            @workers.call(operation)
          end
        end
      end
    end
  end
end
