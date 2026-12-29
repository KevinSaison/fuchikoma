# frozen_string_literal: true

require_relative "task/supervision"

module Fuchikoma
  module Runtime
    # A fiber managed by the runtime, made by Fuchikoma::Runtime.spawn.
    #
    # Tasks form a tree. A task does not finish before its children have. When it
    # raises or is cancelled, its children are cancelled. When a child fails and
    # nothing waited for it, the parent fails with the same error once its own
    # block is done.
    #
    # A supervised task, such as a connection or a request, reports its own error
    # and never fails its parent.
    class Task
      include Supervision

      # Errors that fail a task. Others, such as Interrupt, stop the loop.
      FAILURES = [StandardError, ScriptError, SystemStackError].freeze
      private_constant :FAILURES

      attr_reader :name

      # @api private
      def self.start(context, name: nil, parent: nil, supervised: false, &block)
        task = new(context, name, parent, supervised)
        task.__send__(:launch, block)
        task
      end

      def initialize(context, name, parent, supervised)
        @context = context
        @name = name
        @parent = parent
        @supervised = supervised
        # Closed when the task finishes, which wakes every waiter.
        @done = Thread::Queue.new
        # For the waits with a time limit. Ruby times Queue#pop on the real
        # clock, which a scheduler with virtual time cannot move.
        @lock = Thread::Mutex.new
        @ended = Thread::ConditionVariable.new
        @cancel_requested = @cancelled = @observed = false
        @value = @error = nil
        prepare_supervision
      end
      private_class_method :new

      # Waits for the task, and returns the value of its block or raises its
      # error. Raises Fuchikoma::TaskCancelled when it was cancelled.
      def wait
        raise Error, "a task cannot wait for itself" if equal?(@context.task(Fiber[Scheduler::TAG]))

        @observed = true
        @done.pop
        raise TaskCancelled, "the task #{name.inspect} was cancelled" if @cancelled

        error = @error
        raise error if error

        @value
      end

      # Waits for the task to finish, however it did, for +timeout+ seconds at
      # most, and returns it.
      #
      # @api private
      def join(timeout = nil)
        @lock.synchronize { @ended.wait(@lock, timeout) unless finished? }
        self
      end

      # Hands an error that the task lives with to the error handler.
      #
      # @api private
      def report(error)
        @context.report(self, error)
      end

      # Asks the task and its children to stop: Fuchikoma::Cancelled is raised
      # where each one waits, or at its next wait. A task that never waits
      # cannot be cancelled. Asking twice, or after it finished, does nothing.
      def cancel
        return if @cancel_requested || finished?

        @cancel_requested = true
        @context.scheduler.interrupt_tagged(@id, Cancelled.new("task cancelled"))
        cancel_children
      end

      def finished?
        @done.closed?
      end

      # Starts a child of this task. Used by the runtime; applications call
      # Fuchikoma::Runtime.spawn.
      #
      # @api private
      def spawn(name: nil, supervised: false, &)
        raise Error, "the task #{self.name.inspect} has finished" if finished?

        Task.start(@context, name: name, parent: self, supervised: supervised, &)
      end

      private

      def launch(block)
        @id = @context.add(self)
        @parent&.adopt(self)
        Fiber.schedule do
          Fiber[Scheduler::TAG] = @id
          run(block)
        end
      end

      def run(block)
        @value = block.call
        join_children
      rescue Cancelled
        @cancelled = true
      rescue *FAILURES => e
        @error = e
      ensure
        finish
      end

      def finish
        stop_children
        # A cancellation that comes from now on must not stop what follows.
        Fiber[Scheduler::TAG] = nil
        @done.close
        @lock.synchronize { @ended.broadcast }
        @context.remove(@id)
        tell_parent_and_report
      end

      def tell_parent_and_report
        error = @error
        @parent&.child_finished(self, !@supervised && !error.nil?)
        @context.report(self, error) if @supervised && error
      end
    end
  end
end
