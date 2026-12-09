# frozen_string_literal: true

require "bundler/setup"
require "rails"
require "action_controller/railtie"
require_relative "../../shared"

module RailsBench
  # An API only application, as `rails new --api` configures it.
  class Application < Rails::Application
    config.load_defaults 8.1
    config.api_only = true
  end
end
