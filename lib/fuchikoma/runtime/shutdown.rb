# frozen_string_literal: true

module Fuchikoma
  module Runtime
    # The graceful shutdown of one loop, in the steps of RFC 001: ask what
    # accepts work to stop, wait for the tasks, cancel those that remain, wait
    # again (0.1 s at least), and give up.
    class Shutdown
      # Ends a loop whose tasks did not stop. It is raised in no task, so none
      # can rescue it.
      class GiveUp < Exception # rubocop:disable Lint/InheritException
      end

      # What a loop that was given up leaves behind. Its fibers stay referenced:
      # Ruby crashes if it resumes a fiber that was collected (bug #22532).
      @abandoned = []

      # Seconds a cancelled task has at least, so that its +ensure+ blocks run.
      MINIMUM_GRACE = 0.1
      private_constant :MINIMUM_GRACE

      class << self
        attr_reader :abandoned
      end

      def initialize(context, drain_timeout:, cancel_grace:)
        @context = context
        @drain_timeout = drain_timeout
        @cancel_grace = cancel_grace
        @hooks = []
        @requested = @forced = false
      end

      # Whether tasks had to be cancelled.
      def forced?
        @forced
      end

      # Calls the block when the shutdown is asked for, or now if it was.
      def on_request(&hook)
        @requested ? hook.call : @hooks << hook
      end

      # Starts the shutdown and returns at once. Asking again does nothing.
      def request
        return if @requested

        @requested = true
        watch
        @hooks.each(&:call)
        @hooks.clear
      end

      private

      # A fiber of its own, outside the tasks, so that no cancel reaches it.
      def watch
        Fiber.schedule do
          Fiber[Scheduler::TAG] = nil
          supervise(@context.root)
        end
      end

      def supervise(root)
        return if root.join(@drain_timeout).finished?

        @forced = true
        root.cancel
        return if root.join([@cancel_grace, MINIMUM_GRACE].max).finished?

        @context.report_unstopped
        raise GiveUp
      end
    end
  end
end
