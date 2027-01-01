# frozen_string_literal: true

require "socket"

module Fuchikoma
  module Runtime
    module HTTP
      module H2
        # One HTTP/2 connection. Its fiber reads, and feeds the protocol through the
        # FrameGuard; each request is answered in a task of its own; one more task
        # writes.
        class Session
          include Delivery

          BLOCK = 16 * 1024
          private_constant :BLOCK

          def initialize(connection, limits, app)
            @connection = connection
            @socket = connection.socket
            @limits = limits
            @guard = FrameGuard.new(limits)
            @output = Output.new(@socket, limits)
            @goodbye = Goodbye.new(@output)
            @protocol = protocol
            answerer = Answerer.new(app, Responder.new(@protocol, @output, limits))
            @streams = Streams.new(connection, limits, answerer, @goodbye)
            @deadlines = Deadlines.new(limits, @guard, @streams)
          end

          # Serves the connection until it ends. +received+ is what was already read
          # of it.
          def run(received)
            writer = Runtime.current_task.spawn(name: "http2 writer", supervised: true) { @output.run }
            @connection.on_drain { @streams.go_away }
            serve(received)
          ensure
            finish(writer) if writer
          end

          private

          def protocol
            server = Protocol.new(settings_max_concurrent_streams: @limits.max_concurrent_streams,
                                  settings_max_header_list_size: @limits.max_header_bytes)
            server.on(:frame) { |bytes| @output << bytes }
            server.on(:stream) { |stream| @streams.open(stream) }
            server
          end

          def serve(received)
            pump(received)
          rescue Refusal => e
            @streams.go_away(e.code)
          rescue ::HTTP2::Error::Error
            @streams.go_away(PROTOCOL_ERROR)
          rescue IOError, SystemCallError
            # The client went away. That is not a failure of the server.
          end

          def pump(bytes)
            while bytes
              @guard << bytes
              apply_frames
              sleep(0)
              bytes = receive
            end
          end

          def apply_frames
            while (frame = @guard.next_frame)
              @protocol << frame.bytes unless late_update?(frame)
              after(frame)
              @output.wait while @output.full?
            end
          end

          # http-2 1.3.2 gives the room of a WINDOW_UPDATE for a closed stream to
          # the connection, so such a frame is not passed to it.
          def late_update?(frame)
            frame.type == WINDOW_UPDATE && frame.size == 4 && @streams.over?(frame.stream)
          end

          def after(frame)
            case frame.type
            when HEADERS, CONTINUATION, DATA then advance(frame.stream)
            when RST_STREAM then @streams.reset_by_client(frame.stream)
            end
            wake(frame)
            @deadlines.follow(frame)
          end

          def advance(stream)
            @streams.advance(stream) unless @guard.in_header_block?
          end

          # A response may be waiting for the room these give, or for the end of its
          # stream.
          def wake(frame)
            @output.progress if [RST_STREAM, SETTINGS, WINDOW_UPDATE].include?(frame.type)
          end

          # The next bytes, or nil when the connection is to be closed.
          def receive
            loop do
              wait = @deadlines.remaining
              return hear(within(wait) { @socket.readpartial(BLOCK) }) if wait.positive?
              return unless @deadlines.survive?
            rescue Expired
              next
            end
          rescue EOFError
            nil
          end

          def hear(bytes)
            @output.heard
            bytes
          end

          def finish(writer)
            @streams.cancel
            @output.close
            writer.join
            drop if @goodbye.said?
          end

          # Closes as an HTTP/1.1 connection does after its last response.
          def drop
            linger(@socket)
          rescue Expired, IOError, SystemCallError
            # The client is gone or does not close: the socket is closed anyway.
          end
        end
      end
    end
  end
end
