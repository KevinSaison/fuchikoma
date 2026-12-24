# frozen_string_literal: true

module Fuchikoma
  module Runtime
    # The scheduler adapter interface of RFC 001. An adapter is a Ruby
    # <tt>Fiber::Scheduler</tt> with two methods of its own:
    #
    # [run]    Runs the event loop until no scheduled fiber is waiting.
    # [close]  Releases the adapter. Fibers still waiting are abandoned, and
    #          their +ensure+ blocks do not run.
    #
    # Fuchikoma::Runtime::Scheduler::Contract checks an adapter.
    #
    # @example
    #   require "fuchikoma"
    #
    #   scheduler = Fuchikoma::Runtime::Scheduler.default
    #   Fiber.set_scheduler(scheduler)
    #   Fiber.schedule do
    #     sleep(0.1)
    #     puts "second"
    #   end
    #   puts "first"
    #   scheduler.run
    #   Fiber.set_scheduler(nil)
    module Scheduler
      # What an adapter must answer to on every supported Ruby. +yield+ and
      # +fiber_interrupt+ are only called by Ruby 4.0 and later.
      REQUIRED_METHODS = %i[
        run close fiber kernel_sleep block unblock yield io_wait io_select
        process_wait address_resolve timeout_after fiber_interrupt
      ].freeze

      # A new default adapter, for the calling thread.
      def self.default
        IOEvent.new
      end

      # The names in REQUIRED_METHODS that +adapter+ does not answer to.
      def self.missing_methods(adapter)
        REQUIRED_METHODS.reject { |name| adapter.respond_to?(name) }
      end
    end
  end
end

require_relative "scheduler/io_event"
