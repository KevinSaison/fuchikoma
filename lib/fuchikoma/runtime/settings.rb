# frozen_string_literal: true

module Fuchikoma
  module Runtime
    # Checks the values assigned to the settings of the runtime. A class that
    # includes it says under which name its settings are read.
    module Settings
      private

      def positive_integer(name, value)
        return value if value.is_a?(Integer) && value.positive?

        reject(name, "a positive Integer", value)
      end

      def boolean(name, value)
        return value if [true, false].include?(value)

        reject(name, "true or false", value)
      end

      def seconds(name, value, zero:)
        if value.is_a?(Integer) || value.is_a?(Float)
          number = value.to_f
          return number if number.finite? && (zero ? number >= 0 : number.positive?)
        end

        reject(name, zero ? "a number of seconds, zero or more" : "a number of seconds above zero", value)
      end

      # Only numbers are quoted in the message: anything else could be a secret
      # assigned to the wrong setting.
      def reject(name, expected, value)
        got = value.is_a?(Numeric) || value.nil? ? value.inspect : "an instance of #{value.class}"
        raise ConfigurationError, "#{section}.#{name} must be #{expected}, got #{got}"
      end
    end
  end
end
