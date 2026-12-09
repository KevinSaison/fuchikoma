# frozen_string_literal: true

Rage.configure do
  config.server.port = Integer(ENV.fetch("PORT"))
  # Rage starts one worker per core by default; every application gets the same.
  config.server.workers_count = Integer(ENV.fetch("BENCH_WORKERS"))
  # No application writes a log line per request.
  config.logger = Rage::Logger.new($stdout)
  config.log_level = Logger::WARN
end
