# frozen_string_literal: true

module Fuchikoma
  # The configuration of one application: one typed object per part of the
  # framework. A misspelt setting raises NoMethodError instead of being stored.
  #
  # @example
  #   require "fuchikoma"
  #
  #   config = Fuchikoma::Config.new
  #   config.runtime.max_connections # => 10000
  class Config
    # The settings of the fiber runtime, a Fuchikoma::Runtime::Config.
    attr_reader :runtime

    def initialize
      @runtime = Runtime::Config.new
    end

    # Freezes every part too, so that no setting can change afterwards.
    def freeze
      runtime.freeze
      super
    end
  end
end
