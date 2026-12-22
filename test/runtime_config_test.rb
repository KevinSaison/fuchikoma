# frozen_string_literal: true

require "etc"
require "test_helper"
require "fuchikoma"

class RuntimeConfigTest < Minitest::Test
  COUNTS = %i[max_connections offload_threads offload_queue].freeze
  DURATIONS = %i[stall_threshold drain_timeout cancel_grace].freeze

  def setup
    @config = Fuchikoma::Runtime::Config.new
  end

  def test_defaults_are_those_of_the_runtime_rfc
    assert_equal 10_000, @config.max_connections
    assert_equal [Etc.nprocessors, 4].max, @config.offload_threads
    assert_equal 1_000, @config.offload_queue
    assert_in_delta 0.1, @config.stall_threshold
    assert_in_delta 30.0, @config.drain_timeout
    assert_in_delta 5.0, @config.cancel_grace
  end

  def test_counts_accept_positive_integers
    COUNTS.each do |name|
      @config.public_send(:"#{name}=", 7)

      assert_equal 7, @config.public_send(name), name
    end
  end

  def test_counts_refuse_anything_else_and_keep_the_previous_value
    COUNTS.each do |name|
      before = @config.public_send(name)
      [0, -1, 1.5, 2.0, "10", nil, true].each { |value| assert_refused(name, value) }

      assert_equal before, @config.public_send(name), name
    end
  end

  def test_durations_are_read_back_as_floats
    DURATIONS.each do |name|
      @config.public_send(:"#{name}=", 2)

      assert_instance_of Float, @config.public_send(name), name
      assert_in_delta 2.0, @config.public_send(name)
    end
  end

  def test_durations_refuse_what_is_not_a_finite_positive_number
    DURATIONS.each do |name|
      before = @config.public_send(name)
      [-1, -0.1, Float::INFINITY, Float::NAN, 1r, "5", nil].each { |value| assert_refused(name, value) }

      assert_in_delta before, @config.public_send(name), 0.0, name
    end
  end

  def test_only_the_shutdown_durations_may_be_zero
    @config.drain_timeout = 0
    @config.cancel_grace = 0

    assert_in_delta 0.0, @config.drain_timeout
    assert_in_delta 0.0, @config.cancel_grace
    assert_refused(:stall_threshold, 0)
  end

  def test_the_message_names_the_setting_and_the_number
    error = assert_refused(:max_connections, -3)

    assert_equal "runtime.max_connections must be a positive Integer, got -3", error.message
  end

  def test_the_message_does_not_quote_a_value_that_is_not_a_number
    error = assert_refused(:drain_timeout, "s3cr3t-token")

    refute_includes error.message, "s3cr3t-token"
    assert_includes error.message, "an instance of String"
  end

  private

  def assert_refused(name, value)
    assert_raises(Fuchikoma::ConfigurationError, "#{name} accepted #{value.class}") do
      @config.public_send(:"#{name}=", value)
    end
  end
end
