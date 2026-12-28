# frozen_string_literal: true

module Fuchikoma
  module Runtime
    # What one running loop knows: its scheduler, its tasks by id and where the
    # errors of supervised tasks go.
    #
    # Only the id of a task is kept in Fiber storage, which RFC 001 reserves for
    # frozen values.
    class Context
      # Prints a failure without its message.
      REPORT = lambda do |task, error|
        warn(["fuchikoma: task #{task.name.inspect} failed with #{error.class}", *error.backtrace].join("\n  "))
      end

      attr_reader :scheduler, :shutdown, :root

      def initialize(scheduler, on_error, config)
        @shutdown = Shutdown.new(self, drain_timeout: config.drain_timeout, cancel_grace: config.cancel_grace)
        @root = nil
        @scheduler = scheduler
        @on_error = on_error
        @tasks = {}
        @last_id = 0
      end

      def add(task)
        id = (@last_id += 1)
        @tasks[id] = task
        @root ||= task
        id
      end

      def remove(id)
        @tasks.delete(id)
      end

      def task(id)
        @tasks[id]
      end

      # An error handler that fails must not stop the loop.
      # Reports the tasks that hold the others back: those without a child.
      def report_unstopped
        @tasks.values.select(&:childless?).each do |task|
          report(task, TaskNotStopped.new("the task #{task.name.inspect} did not stop when cancelled"))
        end
      end

      def report(task, error)
        @on_error.call(task, error)
      rescue StandardError => e
        warn("fuchikoma: the error handler failed with #{e.class}")
      end
    end
    private_constant :Context
  end
end
