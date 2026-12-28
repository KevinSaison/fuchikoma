# frozen_string_literal: true

module Fuchikoma
  # Base class of the errors Fuchikoma raises itself.
  class Error < StandardError
  end

  # A setting was given a value it cannot take.
  class ConfigurationError < Error
  end

  # Raised inside a task that is being cancelled, where it waits. It is not a
  # StandardError, so that a bare +rescue+ does not swallow it. Code that rescues
  # it must raise it again.
  class Cancelled < Exception # rubocop:disable Lint/InheritException
  end

  # Reported for a task that went on after a shutdown cancelled it.
  class TaskNotStopped < Error
  end

  # Raised by Task#wait when the task was cancelled.
  class TaskCancelled < Error
  end
end
