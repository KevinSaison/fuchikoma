# frozen_string_literal: true

module Fuchikoma
  # A Fuchikoma application. Each one owns its configuration: there is no global
  # setting shared between two applications.
  #
  # It does not serve requests yet. Fuchikoma::Runtime::Server accepts
  # connections and Fuchikoma::Runtime::HTTP::Handler answers them; Rack comes
  # with a later commit of v0.1.0.
  #
  # @example
  #   require "fuchikoma"
  #
  #   app = Fuchikoma::Application.new do |config|
  #     config.runtime.max_connections = 5_000
  #   end
  #   app.config.runtime.max_connections # => 5000
  class Application
    # The settings of this application, a Fuchikoma::Config.
    attr_reader :config

    # Creates an application with the default settings, and yields them when a
    # block is given.
    def initialize
      @config = Config.new
      yield @config if block_given?
    end
  end
end
