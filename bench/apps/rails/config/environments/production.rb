# frozen_string_literal: true

Rails.application.configure do
  config.enable_reloading = false
  config.eager_load = true
  config.consider_all_requests_local = false
  # The generated file forces HTTPS. The benchmark speaks plain HTTP.
  config.assume_ssl = false
  config.force_ssl = false
  # No application writes a log line per request.
  config.logger = ActiveSupport::Logger.new($stdout)
  config.log_level = :warn
  config.active_support.report_deprecations = false
end
