# frozen_string_literal: true

module Fuchikoma
  module Runtime
    module HTTP
      # Reads the body of a request, whose length is given by Content-Length or
      # by the chunked coding. Anything that leaves the length in doubt is
      # refused.
      module Body
        LENGTH = /\A\d{1,18}\z/
        CHUNK_LINE = /\A([0-9A-Fa-f]{1,16})([\t ]*;[\t -~\x80-\xFF]*)?\z/n
        MAX_CHUNK_LINE = 1_024
        # A body may come in this many chunks, and one more for each CHUNK_SIZE
        # bytes of max_body. Each chunk costs time, however small it is.
        CHUNKS = 1_024
        CHUNK_SIZE = 64
        EMPTY = "".b.freeze
        private_constant :LENGTH, :CHUNK_LINE, :MAX_CHUNK_LINE, :CHUNKS, :CHUNK_SIZE, :EMPTY

        class << self
          # The number of bytes to come, :chunked, or nil when there is no body.
          # Raises before anything of the body is read.
          def framing(request, limits)
            coding = request.headers["transfer-encoding"]
            return chunked(request, coding) if coding

            length = request.headers["content-length"]
            return unless length
            raise ParseError, 400 unless LENGTH.match?(length)
            raise ParseError, 413 if length.to_i > limits.max_body

            length.to_i unless length.to_i.zero?
          end

          def read(reader, framing, limits)
            case framing
            when nil then EMPTY
            when Integer then reader.bytes(framing)
            else read_chunks(reader, limits)
            end
          end

          private

          def chunked(request, coding)
            # With both, or in HTTP/1.0, a server in front could cut the request
            # elsewhere than this one.
            raise ParseError, 400 if request.headers.key?("content-length") || request.version == "1.0"

            codings = coding.downcase.split(",").map(&:strip)
            raise ParseError, 400 unless codings.last == "chunked"
            raise ParseError, 501 unless codings.size == 1

            :chunked
          end

          def read_chunks(reader, limits)
            body = String.new(encoding: Encoding::BINARY)
            each_chunk_size(reader, limits) { |size| read_chunk(reader, body, size, limits) }
            # Trailer fields are checked like headers, and dropped.
            Parser.fields(reader, limits)
            body
          end

          # Yields the size of each chunk, up to the last one, which is empty.
          def each_chunk_size(reader, limits)
            extensions = limits.max_header_bytes
            chunks = CHUNKS + (limits.max_body / CHUNK_SIZE)
            loop do
              size, extension = chunk_line(reader)
              raise ParseError, 400 if (extensions -= extension).negative?
              break if size.zero?
              raise ParseError, 413 if (chunks -= 1).negative?

              yield size
            end
          end

          # The size of a chunk, and the bytes taken by its extensions.
          def chunk_line(reader)
            match = CHUNK_LINE.match(reader.line(MAX_CHUNK_LINE, too_long: 400)) or raise ParseError, 400
            [match[1].to_s.to_i(16), match[2].to_s.bytesize]
          end

          def read_chunk(reader, body, size, limits)
            raise ParseError, 413 if body.bytesize + size > limits.max_body

            body << reader.bytes(size)
            raise ParseError, 400 unless reader.bytes(2) == "\r\n"
          end
        end
      end
    end
  end
end
