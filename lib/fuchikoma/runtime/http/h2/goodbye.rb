# frozen_string_literal: true

module Fuchikoma
  module Runtime
    module HTTP
      module H2
        # How the server ends a connection: GOAWAY, then, once nothing is left to
        # answer, the end of the writing side. It writes the frame itself, because the
        # library, once it has sent one, no longer takes the WINDOW_UPDATE frames that
        # the responses still running need.
        class Goodbye
          # The last stream that will be served, once said.
          attr_reader :last_id

          def initialize(output)
            @output = output
            @last_id = nil
          end

          def said?
            !@last_id.nil?
          end

          # Says GOAWAY, once.
          def say(code, last_id)
            return if said?

            @last_id = last_id
            @output << [0, 8, GOAWAY, 0, 0, last_id, code].pack("CnCCNNN")
          end

          # Nothing will follow: the writer sends what is left and half-closes.
          # The fiber that reads goes on until the client closes, so that no frame
          # is left unread, which would reset the connection and lose the end of
          # a response.
          def wind_up
            @output.finish
          end
        end
      end
    end
  end
end
