# frozen_string_literal: true

module Fuchikoma
  module Runtime
    class Server
      # One accepted connection, as the block of a Server receives it.
      class Connection
        attr_reader :socket

        def initialize(socket)
          @socket = socket
        end

        # Runs the block in a task of its own, a supervised child of the calling
        # one, and returns that Task once it has finished. An error in the block
        # is reported and does not reach the caller, unless it asks with
        # Task#wait, which also gives the value of the block.
        def request(&)
          Runtime.current_task.spawn(name: "request", supervised: true, &).join
        end
      end
    end
  end
end
