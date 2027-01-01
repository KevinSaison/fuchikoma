# frozen_string_literal: true

require "http/2"

require_relative "h2/frames"
require_relative "h2/header_block"
require_relative "h2/idle_frames"
require_relative "h2/client_settings"
require_relative "h2/protocol"
require_relative "h2/frame_guard"
require_relative "h2/fields"
require_relative "h2/output"
require_relative "h2/goodbye"
require_relative "h2/exchange"
require_relative "h2/responder"
require_relative "h2/answerer"
require_relative "h2/reset_budget"
require_relative "h2/streams"
require_relative "h2/deadlines"
require_relative "h2/session"

module Fuchikoma
  module Runtime
    module HTTP
      # HTTP/2 as RFC 9113 writes it, on the +http-2+ gem. RFC 007 gives the
      # choices made here. A Handler comes here when a connection opens with
      # the HTTP/2 preface.
      #
      # The gem is called ::HTTP2; this module is not, so that the two are never
      # taken for one another.
      module H2
        # What a client sends first.
        PREFACE = ::HTTP2::CONNECTION_PREFACE_MAGIC.b.freeze
      end
    end
  end
end
