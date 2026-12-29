# frozen_string_literal: true

require "fuchikoma"

require_relative "deterministic/selector"
require_relative "deterministic/timers"

module Fuchikoma
  module Runtime
    module Scheduler
      # A scheduler for tests, as RFC 001 describes: a seed orders the fibers
      # that are ready to run, and time is virtual. The same seed gives the same
      # interleaving for what the scheduler controls. Input from outside,
      # processes and threads are not covered.
      #
      # Time only moves when no fiber can run: it then jumps to the next time
      # limit, so that a +sleep+ of an hour takes no time. Before it does, a
      # thread started since the scheduler was created has one real second to
      # wake a fiber, once: a thread that lets it pass is not waited for again.
      # IO that a fiber waits for has one millisecond. Only waits that go
      # through the scheduler are virtual. Process.clock_gettime and Time.now
      # still tell the real time.
      #
      # Fuchikoma::Testing.run is the short way to use it.
      #
      # @example
      #   require "fuchikoma/runtime/scheduler/deterministic"
      #
      #   scheduler = Fuchikoma::Runtime::Scheduler::Deterministic.new(seed: 1)
      #   Fuchikoma::Runtime.run(scheduler: scheduler) { sleep(3600) }
      #   scheduler.now # => 3600.0
      class Deterministic < IOEvent
        # Real seconds given to input that is on its way, and to a thread of the
        # adapter, before virtual time moves.
        IO_GRACE = 0.001
        THREAD_GRACE = 1.0
        private_constant :IO_GRACE, :THREAD_GRACE

        attr_reader :seed

        def initialize(seed:)
          @seed = seed
          @random = Random.new(seed)
          # The threads that virtual time does not wait for.
          @ignored = Thread.list
          super(selector: Selector.new(Fiber.current, @random))
          @timers = Timers.new(@selector)
        end

        # The virtual time, in seconds since the scheduler was created.
        def now
          @timers.now
        end

        # Ruby times Queue#pop and SizedQueue#push on the real clock, and goes
        # on waiting until it says the time is up. So when virtual time runs
        # out for one of them, the loop sleeps what is left of the real time.
        def block(blocker, timeout = nil)
          return super unless timeout && (blocker.is_a?(Thread::Queue) || blocker.is_a?(Thread::SizedQueue))

          deadline = real_time + timeout
          woken = super
          Fiber.blocking { sleep([deadline - real_time, 0].max) } unless woken
          woken
        end

        private

        def real_time
          Process.clock_gettime(Process::CLOCK_MONOTONIC)
        end

        def run_once
          progressed = @selector.ready?
          progressed = @selector.select(0).positive? || progressed
          @timers.fire
          return if progressed || @selector.ready? || @waiting.empty?

          idle
        end

        # Nothing can run: waits for the outside, or lets time pass.
        def idle
          interval = @timers.wait_interval
          return @selector.select(nil) unless interval

          threads = Thread.list - @ignored
          return if arrives?(threads)

          @ignored.concat(threads)
          @timers.advance(interval)
        end

        # Whether something from outside wakes the loop before time moves.
        def arrives?(threads)
          grace = IO_GRACE if @selector.awaiting_io?
          grace = THREAD_GRACE if threads.any?
          return false unless grace

          @selector.select(grace).positive? || @selector.ready?
        end

        # Without the hook, Ruby runs these operations on the loop, in order.
        def add_blocking_operations; end
      end
    end
  end
end
