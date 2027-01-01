# frozen_string_literal: true

require "server_helper"

# Talks HTTP/2 to a server, frame by frame when a test needs it.
module H2Helper
  include ServerHelper

  HTTP = Fuchikoma::Runtime::HTTP
  PREFACE = "PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n".b
  PSEUDO = [[":method", "GET"], [":scheme", "http"], [":authority", "a"], [":path", "/"]].freeze
  # Error codes.
  PROTOCOL_ERROR = 1
  FRAME_SIZE_ERROR = 6
  CALM = 11
  ECHO = lambda do |request|
    [200, { "content-type" => "text/plain" },
     ["#{request.request_method} #{request.path} #{request.version} #{request.body}"]]
  end
  TYPES = { data: 0, headers: 1, priority: 2, rst: 3, settings: 4, ping: 6, goaway: 7, window: 8,
            continuation: 9 }.freeze

  # One response as a client gathers it.
  Answer = Struct.new(:headers, :body, :done, :reset) do
    def status
      headers[":status"].to_i
    end
  end

  # A client on the protocol library, for what a well-behaved one does.
  class Client
    attr_reader :answers, :goaway, :socket

    def initialize(socket, settings = {})
      @socket = socket
      @answers = {}
      @goaway = nil
      @protocol = ::HTTP2::Client.new(**settings)
      @protocol.on(:frame) { |bytes| @socket.write(bytes) }
      @protocol.on(:goaway) { |_last, code, _| @goaway = code }
    end

    # Sends a request and returns the Answer that will be filled in.
    def request(path, method: "GET", body: nil, headers: [], finish: true)
      stream = @protocol.new_stream
      answer = Answer.new({}, "".b, false, nil)
      @answers[stream.id] = answer
      follow(stream, answer)
      pairs = [[":method", method], [":scheme", "http"], [":authority", "a"], [":path", path], *headers]
      stream.headers(pairs, end_stream: body.nil? && finish)
      stream.data(body.dup, end_stream: finish) if body
      [stream, answer]
    end

    # Reads until the block is true, or the server closes.
    def read_until
      @protocol << @socket.readpartial(16_384) until yield
    rescue EOFError
      nil
    end

    def close_requested?
      !@goaway.nil?
    end

    private

    def follow(stream, answer)
      stream.on(:headers) { |pairs| pairs.each { |name, value| answer.headers[name] = value } }
      stream.on(:data) { |bytes| answer.body << bytes }
      stream.on(:close) do |error|
        answer.done = true
        answer.reset = error
      end
    end
  end

  private

  def h2(app, limits: HTTP::Limits.new, &)
    serving(HTTP::Handler.new(limits, &app), &)
  end

  def client(port, **settings)
    Client.new(connect(port), settings)
  end

  def limits(**values)
    values.each_with_object(HTTP::Limits.new) { |(name, value), all| all.public_send("#{name}=", value) }
  end

  # One request on a connection of its own, and its Answer once complete.
  def fetch(port, path, settings_initial_window_size: nil, **request)
    settings = settings_initial_window_size ? { settings_initial_window_size: settings_initial_window_size } : {}
    http = client(port, **settings)
    _, answer = http.request(path, **request)
    http.read_until { answer.done }
    answer
  end

  # One request for each path, all on the same connection.
  def fetch_all(port, paths, **settings)
    http = client(port, **settings)
    answers = paths.map { |path| http.request(path).last }
    http.read_until { answers.all?(&:done) }
    answers
  end

  # The frames a server sends to a client that sends +bytes+ and then ends.
  def sent_after(port, *bytes)
    socket = raw(port)
    bytes.each do |one|
      socket.write(one)
      sleep(0.01)
    end
    sleep(0.05)
    socket.close_write
    frames_from(socket)
  end

  # The error code of the GOAWAY a client gets for +bytes+.
  def refusal_of(bytes, settings: "", app: ECHO)
    code = nil
    h2(app) do |port|
      socket = raw(port, settings)
      socket.write(bytes)
      code = goaway_from(socket)
    rescue Errno::EPIPE, Errno::ECONNRESET
      code = :reset
    end
    code
  end

  def frame(type, flags: 0, stream: 0, payload: "")
    bytes = payload.b
    [bytes.bytesize >> 16, bytes.bytesize & 0xffff, TYPES.fetch(type, type), flags, stream].pack("CnCCN") + bytes
  end

  def block(*extra, path: "/", method: "GET")
    pairs = [[":method", method], [":scheme", "http"], [":authority", "a"], [":path", path], *extra]
    ::HTTP2::Header::Compressor.new.encode(pairs)
  end

  # A connection opened by hand, with the preface and the settings sent.
  def raw(port, settings = "")
    socket = connect(port)
    socket.write(PREFACE, frame(:settings, payload: settings))
    socket
  end

  # A connection whose windows never hold the server back.
  def with_all_the_room(port)
    socket = raw(port, [4, (2**31) - 1].pack("nN"))
    socket.write(frame(:window, payload: [(2**31) - 70_000].pack("N")))
    socket
  end

  # Every frame the server sends until it closes, as [type, flags, stream, payload].
  def frames_from(socket)
    bytes = socket.read.to_s.b
    frames = []
    until bytes.bytesize < 9
      high, low, type, flags, stream = bytes.unpack("CnCCN")
      length = (high << 16) | low
      frames << [TYPES.key(type) || type, flags, stream, bytes.byteslice(9, length)]
      bytes = bytes.byteslice(9 + length, bytes.bytesize)
    end
    frames
  end

  # The error code of the GOAWAY the server ends the connection with.
  def goaway_from(socket)
    goaway = frames_from(socket).reverse.find { |type, *| type == :goaway }
    goaway && goaway.last.unpack("NN").last
  end
end
