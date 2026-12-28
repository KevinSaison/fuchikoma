# frozen_string_literal: true

module Fuchikoma
  module Runtime
    class Task
      # How a task keeps track of its children: it waits for them, cancels them
      # and takes over the error of one that nothing waited for.
      module Supervision
        # @api private
        def adopt(child)
          @children[child] = true
        end

        # @api private
        def child_finished(child, failed)
          @children.delete(child)
          @orphaned << child if failed
          @exits << child
        end

        # The error of the task when nothing waited for it, or nil.
        #
        # @api private
        def childless?
          @children.empty?
        end

        def unobserved_error
          @error unless @observed
        end

        private

        def prepare_supervision
          @children = {}
          @children.compare_by_identity
          # Finished children, in the order they finished.
          @exits = Thread::Queue.new
          @orphaned = []
        end

        def cancel_children
          @children.each_key(&:cancel)
        end

        # Waits for the children, and fails with the error of one nothing waited
        # for.
        def join_children
          loop do
            error = @orphaned.filter_map(&:unobserved_error).first
            raise error if error
            break if @children.empty?

            @exits.pop
          end
        end

        # Cancels what is left, and waits for it even if cancelled meanwhile.
        def stop_children
          cancel_children
          until @children.empty?
            begin
              @exits.pop
            rescue Cancelled
              @cancelled = true
            end
          end
        end
      end
    end
  end
end
