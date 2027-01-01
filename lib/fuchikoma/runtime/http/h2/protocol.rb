# frozen_string_literal: true

module Fuchikoma
  module Runtime
    module HTTP
      module H2
        # The server side of the library. It would end the whole connection on the
        # stream above the limit it announces, even one sent before the client read
        # that limit. Streams refuses such a stream alone instead, so the library's
        # own limit is set out of the way.
        class Protocol < ::HTTP2::Server
          # Streams counts what it holds, and refuses at once what is above the
          # limit, so the library never counts more than one above it.
          def activate_stream(id:, **arguments)
            limit = local_settings.settings_max_concurrent_streams + 2
            super(id: id, **arguments, max_concurrent_streams: limit)
          end
        end
      end
    end
  end
end
