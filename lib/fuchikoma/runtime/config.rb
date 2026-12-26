# frozen_string_literal: true

require "etc"

module Fuchikoma
  module Runtime
    # Settings of the fiber runtime, reached through +config.runtime+. The names
    # and defaults are those of RFC 001. Nothing reads them yet:
    # Fuchikoma::Runtime::Server takes +max_connections+ as an argument.
    #
    # [max_connections]  Positive Integer, default 10,000. Above it, the server
    #                    stops accepting.
    # [offload_threads]  Positive Integer, default the number of processors and
    #                    at least 4. Size of the offload thread pool.
    # [offload_queue]    Positive Integer, default 1,000. Waiting offloads before
    #                    callers are suspended.
    # [stall_threshold]  Seconds above zero, default 0.1. A loop held longer is
    #                    reported.
    # [drain_timeout]    Seconds, zero or more, default 30. Time given to tasks
    #                    to finish at shutdown.
    # [cancel_grace]     Seconds, zero or more, default 5. Time given to
    #                    cancelled tasks to clean up at shutdown.
    #
    # A duration is an Integer or a Float and is read back as a Float. A wrong
    # value raises Fuchikoma::ConfigurationError where it is assigned, and the
    # previous value is kept.
    #
    # @example
    #   require "fuchikoma"
    #
    #   app = Fuchikoma::Application.new
    #   app.config.runtime.drain_timeout = 10
    #   app.config.runtime.drain_timeout # => 10.0
    class Config
      attr_reader :max_connections, :offload_threads, :offload_queue,
                  :stall_threshold, :drain_timeout, :cancel_grace

      def initialize
        @max_connections = 10_000
        @offload_threads = Etc.nprocessors.clamp(4..)
        @offload_queue = 1_000
        @stall_threshold = 0.1
        @drain_timeout = 30.0
        @cancel_grace = 5.0
      end

      def max_connections=(value)
        @max_connections = positive_integer(:max_connections, value)
      end

      def offload_threads=(value)
        @offload_threads = positive_integer(:offload_threads, value)
      end

      def offload_queue=(value)
        @offload_queue = positive_integer(:offload_queue, value)
      end

      def stall_threshold=(value)
        @stall_threshold = seconds(:stall_threshold, value, zero: false)
      end

      def drain_timeout=(value)
        @drain_timeout = seconds(:drain_timeout, value, zero: true)
      end

      def cancel_grace=(value)
        @cancel_grace = seconds(:cancel_grace, value, zero: true)
      end

      private

      def positive_integer(name, value)
        return value if value.is_a?(Integer) && value.positive?

        reject(name, "a positive Integer", value)
      end

      def seconds(name, value, zero:)
        if value.is_a?(Integer) || value.is_a?(Float)
          number = value.to_f
          return number if number.finite? && (zero ? number >= 0 : number.positive?)
        end

        reject(name, zero ? "a number of seconds, zero or more" : "a number of seconds above zero", value)
      end

      # Only numbers are quoted in the message: anything else could be a secret
      # assigned to the wrong setting.
      def reject(name, expected, value)
        got = value.is_a?(Numeric) || value.nil? ? value.inspect : "an instance of #{value.class}"
        raise ConfigurationError, "runtime.#{name} must be #{expected}, got #{got}"
      end
    end
  end
end
