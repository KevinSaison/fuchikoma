# frozen_string_literal: true

require "hanami"
require_relative "../../shared"

module HanamiBench
  # A Hanami application with actions only: no views, no database.
  class App < Hanami::App
    # No application writes a log line per request.
    config.logger.level = :warn
  end
end
