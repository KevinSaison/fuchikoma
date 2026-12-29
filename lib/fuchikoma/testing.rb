# frozen_string_literal: true

require "fuchikoma/runtime/scheduler/deterministic"

module Fuchikoma
  # Helpers for tests. Nothing here is loaded by <tt>require "fuchikoma"</tt>.
  module Testing
    class << self
      # Runs the block as Fuchikoma::Runtime.run does, on a deterministic
      # scheduler. The same +seed+ gives the same interleaving, and time is
      # virtual. The seed is 0, or the FUCHIKOMA_SEED environment variable, so
      # that a test does the same on each run; give other seeds to try other
      # orders. A run that raises says its seed on the standard error.
      #
      # The failure of a supervised task, such as a connection, is raised once
      # the loop has ended, so that a test cannot pass over it.
      #
      # @example
      #   require "fuchikoma/testing"
      #
      #   orders = [0, 1, 2, 3].map do |seed|
      #     order = []
      #     Fuchikoma::Testing.run(seed: seed) do
      #       3.times { |number| Fuchikoma::Runtime.spawn { (sleep(1) && order) << number } }
      #     end
      #     order
      #   end
      #   orders.uniq.size > 1 # => true
      def run(seed: Integer(ENV.fetch("FUCHIKOMA_SEED", "0")), drain_timeout: Runtime::Config.new.drain_timeout,
              cancel_grace: Runtime::Config.new.cancel_grace, &)
        finished = false
        scheduler = Runtime::Scheduler::Deterministic.new(seed: seed)
        value = strictly(scheduler: scheduler, drain_timeout: drain_timeout, cancel_grace: cancel_grace, &)
        finished = true
        value
      ensure
        warn("Fuchikoma::Testing: the run failed with seed #{seed}") unless finished
      end

      private

      # Runtime.run, which then raises the first failure that a task left to
      # the error handler.
      def strictly(**, &)
        failures = [] # : Array[Exception]
        value = Runtime.run(on_error: ->(_task, error) { failures << error }, **, &)
        failure = failures.first
        raise failure if failure

        value
      end
    end
  end
end
