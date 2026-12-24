# frozen_string_literal: true

require "socket"

module Fuchikoma
  module Runtime
    module Scheduler
      class IOEvent
        # The hooks for waits that must not happen on the loop thread.
        module OffLoop
          def process_wait(pid, flags)
            suspend do
              loop do
                status = @selector.process_wait(Fiber.current, pid, flags)
                break status unless status == false
              end
            end
          end

          def io_select(*)
            in_thread { ::IO.select(*) }
          end

          # Uses the resolver of the system, on a thread of its own.
          def address_resolve(hostname)
            host = hostname.split("%", 2).first
            in_thread { ::Addrinfo.getaddrinfo(host, nil).map(&:ip_address).uniq }
          end

          private

          # Joining a thread goes through #block, so only this fiber waits.
          def in_thread
            thread = Thread.new do
              Thread.current.report_on_exception = false
              yield
            end
            thread.value
          ensure
            thread&.kill
          end
        end
      end
    end
  end
end
