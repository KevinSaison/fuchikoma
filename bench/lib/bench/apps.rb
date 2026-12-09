# frozen_string_literal: true

# The benchmark harness.
module Bench
  # A reference application and how to start it.
  #
  #   Bench::APPS.fetch("roda").command # => ["bundle", "exec", "puma", ...]
  App = Data.define(:name, :command) do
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

  APPS = { "rails" => puma, "rage" => rage, "roda" => puma, "hanami" => puma }
         .to_h { |name, command| [name, App.new(name:, command:)] }.freeze
end
