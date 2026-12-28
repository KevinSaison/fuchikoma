# frozen_string_literal: true

module Fuchikoma
  module Runtime
    module HTTP
      # One request, as the block of a Handler receives it. It is frozen.
      #
      # [request_method] The method, as sent: "GET".
      # [path]           The path, still percent-encoded, or "*".
      # [query]          What follows the "?", or an empty String.
      # [version]        "1.1" or "1.0".
      # [headers]        Names in lower case. A repeated field is one value,
      #                  joined with ", ", or with "; " for Cookie.
      # [body]           The whole body, as a binary String.
      # [remote_address] The Addrinfo of the client, or nil when not known.
      # [local_address]  The Addrinfo the client connected to, or nil.
      Request = Data.define(:request_method, :path, :query, :version, :headers, :body,
                            :remote_address, :local_address)
    end
  end
end
