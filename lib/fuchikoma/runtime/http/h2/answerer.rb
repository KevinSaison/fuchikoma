# frozen_string_literal: true

module Fuchikoma
  module Runtime
    module HTTP
      module H2
        # Answers one stream, in the task that the stream was given.
        class Answerer
          # The number of responses sent whole.
          attr_reader :answered

          def initialize(app, responder)
            @app = app
            @responder = responder
            @answered = 0
          end

          # Calls the application and sends what it returns. A block is called when the
          # application asked for the connection to be closed.
          def answer(stream, request)
            status, headers, body = @app.call(request)
            closing = !KeepAlive.response?(headers)
            respond(stream, request, status, headers, body)
            yield if closing
          rescue StandardError, ScriptError, SystemStackError
            respond(stream, request, 500, {}, [])
            raise
          end

          # A request that is not served: its status, then a reset so that the client
          # stops sending.
          def refuse(stream, status)
            @responder.call(stream, status, {}, [])
            stream.close(:no_error) unless stream.closed?
          end

          private

          # Only a response sent whole counts as an answered request.
          def respond(stream, request, status, headers, body)
            head = request.request_method == "HEAD"
            @answered += 1 if @responder.call(stream, status, headers, body, head: head)
          end
        end
      end
    end
  end
end
