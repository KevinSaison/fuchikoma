# frozen_string_literal: true

require "test_helper"
require "fuchikoma"

class ApplicationTest < Minitest::Test
  def test_an_application_starts_with_the_default_settings
    assert_equal 10_000, Fuchikoma::Application.new.config.runtime.max_connections
  end

  def test_the_block_receives_the_configuration_of_the_application
    received = nil
    app = Fuchikoma::Application.new { |config| received = config }

    assert_same app.config, received
  end

  def test_two_applications_do_not_share_settings
    first = Fuchikoma::Application.new { |config| config.runtime.max_connections = 1 }
    second = Fuchikoma::Application.new

    assert_equal 1, first.config.runtime.max_connections
    assert_equal 10_000, second.config.runtime.max_connections
  end

  def test_a_subclass_is_configured_the_same_way
    app = Class.new(Fuchikoma::Application).new { |config| config.runtime.offload_queue = 3 }

    assert_equal 3, app.config.runtime.offload_queue
  end

  def test_a_wrong_setting_in_the_block_stops_the_creation
    assert_raises(Fuchikoma::ConfigurationError) do
      Fuchikoma::Application.new { |config| config.runtime.max_connections = 0 }
    end
  end

  def test_a_misspelt_setting_is_an_error
    config = Fuchikoma::Application.new.config

    assert_raises(NoMethodError) { config.runtime.max_conections = 1 }
    assert_raises(NoMethodError) { config.runtim }
  end

  def test_freezing_the_configuration_freezes_every_part
    config = Fuchikoma::Application.new.config.freeze

    assert_predicate config.runtime, :frozen?
    assert_raises(FrozenError) { config.runtime.max_connections = 2 }
  end
end
