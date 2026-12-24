# frozen_string_literal: true

require "test_helper"
require "fuchikoma/runtime/scheduler/contract"

module SchedulerTests
  SELECTORS = %i[URing EPoll KQueue Select].select { |name| IO::Event::Selector.const_defined?(name) }

  # The default adapter passes the contract with every selector of the platform.
  SELECTORS.each do |selector|
    const_set(:"#{selector}ContractTest", Class.new(Minitest::Test) do
      include Fuchikoma::Runtime::Scheduler::Contract

      define_method(:new_adapter) do
        Fuchikoma::Runtime::Scheduler::IOEvent.new(
          selector: IO::Event::Selector.const_get(selector).new(Fiber.current)
        )
      end
    end)
  end

  class IOEventTest < Minitest::Test
    def setup
      @adapter = Fuchikoma::Runtime::Scheduler.default
    end

    def teardown
      @adapter.close
    end

    def test_the_default_is_the_io_event_adapter
      assert_instance_of Fuchikoma::Runtime::Scheduler::IOEvent, @adapter
    end

    def test_missing_methods_are_named
      missing = Fuchikoma::Runtime::Scheduler.missing_methods(Object.new)

      assert_includes missing, :run
      assert_includes missing, :io_wait
    end

    def test_run_and_close_refuse_another_fiber
      Fiber.new(blocking: true) do
        assert_raises(Fuchikoma::Error) { @adapter.run }
        assert_raises(Fuchikoma::Error) { @adapter.close }
      end.resume
    end

    def test_a_closed_adapter_does_not_run
      @adapter.close

      assert_predicate @adapter, :closed?
      assert_raises(Fuchikoma::Error) { @adapter.run }
    end

    def test_waking_a_fiber_after_close_does_nothing
      @adapter.close

      assert_nil @adapter.unblock(nil, Fiber.current)
    end

    # See the class documentation: this hook crashed Ruby 4.0.10.
    def test_blocking_operations_are_offloaded_where_io_event_can
      assert_equal !defined?(IO::Event::WorkerPool).nil?, @adapter.respond_to?(:blocking_operation_wait)
    end
  end
end
