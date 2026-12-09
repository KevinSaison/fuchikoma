# frozen_string_literal: true

require "bundler/setup"
require "rage"
Bundler.require(*Rage.groups)

require "rage/all"
require_relative "../../shared"

Rage.configure do
  # config/environments/production.rb holds the settings.
end

require "rage/setup"
