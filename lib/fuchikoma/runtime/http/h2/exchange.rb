# frozen_string_literal: true

module Fuchikoma
  module Runtime
    module HTTP
      module H2
        # One stream of a connection: a request as it comes in, then the task
        # that answers it.
        class Exchange
          attr_reader :stream, :request, :body, :deadline
          # The task that answers, once there is one.
          attr_accessor :task

          def initialize(stream, limits)
            @stream = stream
            @limits = limits
            @body = String.new(encoding: Encoding::BINARY)
            @request = @task = @refusal = @broken = nil
            @dispatched = @excess = @invited = false
            @blocks = 0
            @deadline = now + limits.body_timeout
          end

          # Takes what the library reads of the stream.
          def listen
            stream.on(:headers) { |pairs| fields(pairs) }
            stream.on(:data) { |bytes| data(bytes) }
            self
          end

          # A first block of fields is the request, a second one its trailers.
          # The library calls this, so nothing is raised from here: it would
          # take it for an error of its own.
          def fields(pairs)
            return trailers(pairs) if (@blocks += 1) > 1

            @request = Fields.request(pairs, @limits)
          rescue ParseError => e
            @refusal = e.status
          rescue Refusal => e
            @broken = e.code
          end

          # Trailers end their stream, so there is one block of them.
          def trailers(pairs)
            raise Refusal, PROTOCOL_ERROR unless @blocks == 2

            Fields.check_trailers(pairs)
          rescue Refusal => e
            @broken = e.code
          end

          # The error code of a connection whose fields cannot stand, or nil: they
          # are malformed, or trailers did not end the stream. To be asked once the
          # header block has ended.
          def violation
            @broken || (PROTOCOL_ERROR if @blocks > 1 && stream.state != :half_closed_remote)
          end

          # Tells a client that waits for it to send its body.
          def invite
            return unless waits_to_send?

            @invited = true
            # @type var status: Array[[String, String]]
            status = [[":status", "100"]]
            stream.headers(status, end_stream: false)
          end

          # Marks a stream that is not to be served.
          def excess!
            @excess = true
          end

          def excess?
            @excess
          end

          def data(bytes)
            return if @refusal

            @refusal = 413 if @body.bytesize + bytes.bytesize > @limits.max_body
            @body << bytes unless @refusal
          end

          # Answers with +status+ instead of serving the request.
          def reject(status)
            @refusal = status
          end

          # The status of a request that cannot be served, or nil.
          def refusal
            @refusal unless @dispatched
          end

          # Whether the whole request is there and nothing answers it yet.
          def ready?
            !@dispatched && !@refusal && !@request.nil? && stream.state == :half_closed_remote
          end

          # Whether the request is still coming in.
          def receiving?
            !@dispatched
          end

          # The request with its body, which is from now on the task's.
          def dispatch(connection)
            @dispatched = true
            @deadline = nil
            complete(connection, @request || raise(Error, "no request on this stream"))
          end

          # Refuses the stream itself, which the client may then try again.
          def turn_away
            refused
            stream.refuse unless stream.closed?
          end

          # Nothing more is read of this stream.
          def refused
            @dispatched = true
            @deadline = nil
            @body = String.new(encoding: Encoding::BINARY)
          end

          private

          def waits_to_send?
            return false if @invited || @refusal || stream.state != :open

            request = @request
            # http-2 1.3.2 ends the stream with any HEADERS it sends for a HEAD.
            return false if request.nil? || request.request_method == "HEAD"

            request.headers["expect"].to_s.casecmp?("100-continue")
          end

          def complete(connection, request)
            length = request.headers["content-length"]
            raise Refusal, PROTOCOL_ERROR if length && length.to_i != @body.bytesize

            request.with(body: @body.freeze, headers: request.headers.freeze,
                         remote_address: connection.remote_address, local_address: connection.local_address)
          end

          def now
            Process.clock_gettime(Process::CLOCK_MONOTONIC)
          end
        end
      end
    end
  end
end
