# frozen_string_literal: true

require "socket"

require_relative "runtime/context"
require_relative "runtime/shutdown"
require_relative "runtime/signals"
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
      # +scheduler+ is the adapter to run on, created on the calling fiber. It
      # is closed when +run+ returns.
      #
      # With +signals+, SIGINT and SIGTERM call #shutdown. A second signal is
      # not taken: it does what it would without Fuchikoma.
      #
      # A shutdown gives the tasks +drain_timeout+ seconds to finish, then
      # cancels them, and gives up +cancel_grace+ seconds later on those that
      # have not stopped: they are reported with Fuchikoma::TaskNotStopped, and
      # their +ensure+ blocks do not run. When tasks had to be cancelled, +run+
      # returns nil.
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
      def run(on_error: Context::REPORT, signals: false, drain_timeout: Config.new.drain_timeout,
              cancel_grace: Config.new.cancel_grace, scheduler: nil, &block)
        raise Error, "a fiber scheduler is already set on this thread" if Fiber.scheduler || context

        config = shutdown_config(drain_timeout, cancel_grace)
        loop_context = Context.new(scheduler || Scheduler.default, on_error, config)
        root = without_fast_fallback { drive(loop_context, signals ? Signals.new : nil, block) }
        result(root, loop_context.shutdown)
      end

      # Stops the loop without losing the work in progress: servers stop
      # accepting and close their idle connections, and the other tasks go on,
      # within the time limits given to #run. It returns at once.
      #
      # @example
      #   require "fuchikoma"
      #
      #   done = Fuchikoma::Runtime.run do
      #     Fuchikoma::Runtime.shutdown
      #     sleep(0.1)
      #     :finished
      #   end
      #   done # => :finished
      def shutdown
        running.shutdown.request
      end

      # Calls the block when the loop shuts down.
      #
      # @api private
      def on_shutdown(&)
        running.shutdown.on_request(&)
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

      def running
        context || raise(Error, "no loop here: call this inside Fuchikoma::Runtime.run")
      end

      # What #run gives back. A root task that the shutdown cancelled, or gave
      # up on, has no value; an error it had raised is still raised.
      def result(root, shutdown)
        return root.wait unless shutdown.forced?

        # The cancel of the shutdown hides it from Task#wait.
        error = root.unobserved_error
        raise error if error
      end

      # The two times of a shutdown, checked as the settings are.
      def shutdown_config(drain_timeout, cancel_grace)
        config = Config.new
        config.drain_timeout = drain_timeout
        config.cancel_grace = cancel_grace
        config
      end

      def drive(loop_context, signals, block)
        scheduler = loop_context.scheduler
        Thread.current.thread_variable_set(CONTEXT, loop_context)
        Fiber.set_scheduler(scheduler)
        signals&.install
        root = Task.start(loop_context, name: "root", &block)
        signals&.watch(root, loop_context.shutdown)
        signals&.release if run_loop(scheduler)
        root
      ensure
        leave(signals)
      end

      # True when every fiber ended, false when the loop was given up.
      def run_loop(scheduler)
        scheduler.run
        true
      rescue Shutdown::GiveUp
        # Closed first: Ruby would otherwise run the loop again to its end.
        Shutdown.abandoned << scheduler
        scheduler.close
        false
      end

      def leave(signals)
        # Ruby closes the scheduler here.
        Fiber.set_scheduler(nil)
        signals&.close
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
