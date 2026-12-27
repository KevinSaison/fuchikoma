# frozen_string_literal: true

require "socket"

require_relative "runtime/context"
require_relative "runtime/task"
require_relative "runtime/server"
require_relative "runtime/http"

module Fuchikoma
  # The fiber runtime of RFC 001: one loop on one thread, and a tree of tasks.
  module Runtime
    # The thread variable that holds the context of the running loop.
    CONTEXT = :fuchikoma_runtime
    private_constant :CONTEXT

    class << self
      # Starts the loop on the current thread, runs the block as the root task
      # and returns its value once all tasks have finished. It raises what the
      # root task raised.
      #
      # While it runs, <tt>Socket.tcp_fast_fallback</tt> is off, for the whole
      # process: with it, connecting to a host name blocks the loop.
      #
      # +on_error+ is called with a task and its error when a supervised task,
      # such as a connection or a request, fails. By default the class of the
      # error and its backtrace are printed, not its message, which may hold
      # private data.
      #
      # @example
      #   require "fuchikoma"
      #
      #   total = Fuchikoma::Runtime.run do
      #     first = Fuchikoma::Runtime.spawn { sleep(0.1) && 1 }
      #     second = Fuchikoma::Runtime.spawn { sleep(0.1) && 2 }
      #     first.wait + second.wait
      #   end
      #   total # => 3
      def run(on_error: Context::REPORT, &block)
        raise Error, "a fiber scheduler is already set on this thread" if Fiber.scheduler || context

        root = without_fast_fallback { drive(Scheduler.default, on_error, block) }
        root.wait
      end

      # Starts the block as a child of the current task, and returns the Task.
      # The block runs at once, until it first waits. The caller goes on at the
      # next turn of the loop, after fibers that were already due: like any
      # wait, +spawn+ is a point where shared state can change.
      #
      # @example
      #   require "fuchikoma"
      #
      #   Fuchikoma::Runtime.run do
      #     task = Fuchikoma::Runtime.spawn(name: "answer") { 42 }
      #     task.wait # => 42
      #   end
      def spawn(name: nil, &)
        current_task.spawn(name: name, &)
      end

      # The task of the calling fiber, or of the fiber it is nested in.
      def current_task
        context&.task(Fiber[Scheduler::TAG]) || raise(Error, "no task here: call this inside Fuchikoma::Runtime.run")
      end

      private

      def context
        Thread.current.thread_variable_get(CONTEXT)
      end

      def drive(scheduler, on_error, block)
        loop_context = Context.new(scheduler, on_error)
        Thread.current.thread_variable_set(CONTEXT, loop_context)
        Fiber.set_scheduler(scheduler)
        root = Task.start(loop_context, name: "root", &block)
        scheduler.run
        root
      ensure
        # Ruby closes the scheduler here.
        Fiber.set_scheduler(nil)
        Thread.current.thread_variable_set(CONTEXT, nil)
      end

      def without_fast_fallback
        # Untyped, as released versions of RBS do not declare this setting.
        socket = _ = Socket
        return yield unless socket.respond_to?(:tcp_fast_fallback)

        previous = socket.tcp_fast_fallback
        begin
          socket.tcp_fast_fallback = false
          yield
        ensure
          socket.tcp_fast_fallback = previous
        end
      end
    end
  end
end
