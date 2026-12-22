# frozen_string_literal: true

module Fuchikoma
  # Base class of the errors Fuchikoma raises itself.
  class Error < StandardError
  end

  # A setting was given a value it cannot take.
  class ConfigurationError < Error
  end
end
