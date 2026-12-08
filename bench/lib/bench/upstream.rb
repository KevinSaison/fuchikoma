# frozen_string_literal: true

require "json"
require "socket"

module Bench
  # The slow service behind the slow_upstream scenario. GET /delay/:id answers
  # {"id": ":id", "serial": n} after +delay+ seconds. One thread waits for every
  # connection at once, so thousands of waiting requests cost no thread.
  #
  #   upstream = Bench::Upstream.new(port: 0)
  #   thread = Thread.new { upstream.run }
  #   upstream.stop
  #   thread.join
  class Upstream
    DELAY = 0.2
    BACKLOG = 4096
    MAX_HEAD = 8192
    REQUEST = %r{\AGET /delay/([A-Za-z0-9_-]{1,64}) HTTP/1\.[01]\r\n}

    # +due+ is set while a response is waiting for its time.
    Client = Struct.new(:input, :output, :due, :reply, :close)

    attr_reader :port

    def initialize(host: "127.0.0.1", port: 9393, delay: DELAY)
      @server = TCPServer.new(host, port)
      @server.listen(BACKLOG)
      @port = @server.addr[1]
      @delay = delay
      @serial = 0
      @clients = {}
      @wake_reader, @wake_writer = IO.pipe
    end

    # Serves until #stop is called, then closes every socket.
    def run
      loop do
        readable, writable = IO.select(readers, writers, nil, next_timeout)
        break if readable&.include?(@wake_reader)

        readable&.each { |io| io == @server ? accept : read(io) }
        release_due
        writable&.each { |io| write(io) }
      end
    ensure
      close_all
    end

    # Safe to call from another thread or a signal handler, and more than once.
    def stop = @wake_writer.close

    private

    def readers = [@wake_reader, (@server unless @full), *@clients.keys].compact

    def writers = @clients.filter_map { |io, client| io unless client.output.empty? }

    def next_timeout
      due = @clients.each_value.filter_map(&:due).min
      due && [due - now, 0].max
    end

    def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    # Empties the accept queue, so that a burst of connections is not accepted
    # one per turn of the loop.
    def accept
      while (socket = @server.accept_nonblock(exception: false)) != :wait_readable
        @clients[socket] = Client.new(+"", +"")
      end
    rescue Errno::ECONNABORTED
      retry
    rescue Errno::EMFILE, Errno::ENFILE
      # Leave new connections in the queue until a descriptor is free again.
      warn "upstream: out of file descriptors with #{@clients.size} connections"
      @full = true
    end

    def read(socket)
      client = @clients[socket] or return
      chunk = socket.read_nonblock(4096, exception: false)
      return if chunk == :wait_readable
      return drop(socket) if chunk.nil? || client.input.bytesize + chunk.bytesize > MAX_HEAD

      client.input << chunk
      schedule(client)
    rescue SystemCallError, IOError
      drop(socket)
    end

    # Takes the next complete request off the buffer. Pipelined requests wait.
    def schedule(client)
      return if client.due || !client.output.empty?

      head = client.input.slice!(/\A.*?\r\n\r\n/m) or return
      id = head[REQUEST, 1]
      client.close = id.nil? || head.match?(/^connection:\s*close\r$/i) || head.include?(" HTTP/1.0\r\n")
      client.reply = id
      client.due = now + (id ? @delay : 0)
    end

    def release_due
      time = now
      @clients.each_value do |client|
        next unless client.due && client.due <= time

        client.output << response(client.reply, client.close)
        client.due = nil
      end
    end

    def response(id, close)
      status = id ? "200 OK" : "404 Not Found"
      body = id ? JSON.generate("id" => id, "serial" => @serial += 1) : "{}"
      "HTTP/1.1 #{status}\r\nContent-Type: application/json\r\nContent-Length: #{body.bytesize}\r\n" \
        "Connection: #{close ? "close" : "keep-alive"}\r\n\r\n#{body}"
    end

    def write(socket)
      client = @clients[socket] or return
      written = socket.write_nonblock(client.output, exception: false)
      return if written == :wait_writable

      client.output = client.output.byteslice(written..)
      finish(socket, client) if client.output.empty?
    rescue SystemCallError, IOError
      drop(socket)
    end

    def finish(socket, client)
      client.close ? drop(socket) : schedule(client)
    end

    def drop(socket)
      @clients.delete(socket)
      socket.close
      @full = false
    end

    def close_all
      [*@clients.keys, @server, @wake_reader, @wake_writer].each(&:close)
      @clients.clear
    end
  end
end
