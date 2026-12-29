# frozen_string_literal: true

# The benchmark harness.
module Bench
  # The scenarios of bench/README.md.
  SCENARIO_NAMES = %w[hello json slow_upstream routes_10k].freeze

  # A reference application, how to start it and the scenarios it serves.
  #
  #   Bench::APPS.fetch("roda").command # => ["bundle", "exec", "puma", ...]
  App = Data.define(:name, :command, :scenarios) do
    def initialize(name:, command:, scenarios: SCENARIO_NAMES) = super

    def serves?(scenario) = scenarios.include?(scenario)

    def directory = File.expand_path("../../apps/#{name}", __dir__)

    # The settings every application gets. A variable set in +given+ wins, except
    # for the production mode and YJIT, which no run may change.
    def env(given = {})
      DEFAULTS.to_h { |key, value| [key, given.fetch(key, value)] }
              .merge(FIXED, "BUNDLE_GEMFILE" => File.join(directory, "Gemfile"))
    end
  end

  DEFAULTS = {
    "BENCH_HOST" => "127.0.0.1",
    "PORT" => "3000",
    "BENCH_WORKERS" => "1",
    "BENCH_THREADS" => "5",
    "UPSTREAM_URL" => "http://127.0.0.1:9393"
  }.freeze

  # Rails turns YJIT on by itself, so it is on for all of them.
  FIXED = {
    "RUBY_YJIT_ENABLE" => "1",
    "RACK_ENV" => "production",
    "RAILS_ENV" => "production",
    "RAGE_ENV" => "production",
    "HANAMI_ENV" => "production"
  }.freeze

  puma = ["bundle", "exec", "puma", "-C", "../puma.rb", "config.ru"].freeze
  rage = ["sh", "-c", 'exec bundle exec rage server -p "$PORT" -b "$BENCH_HOST"'].freeze

  APPS = [
    App.new(name: "rails", command: puma),
    App.new(name: "rage", command: rage),
    App.new(name: "roda", command: puma),
    App.new(name: "hanami", command: puma),
    # Fuchikoma joins the other scenarios as it gets what they need.
    App.new(name: "fuchikoma", command: ["bundle", "exec", "ruby", "server.rb"].freeze, scenarios: %w[hello].freeze)
  ].to_h { |app| [app.name, app] }.freeze
end
