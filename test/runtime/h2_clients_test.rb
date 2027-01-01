# frozen_string_literal: true

require "test_helper"
require "fuchikoma"
require "h2_helper"

# What ordinary clients do on HTTP/2, and what the server owes them.
class H2ClientsTest < Minitest::Test
  include H2Helper

  def test_streams_sent_before_the_limit_is_known_are_refused_alone
    h2(ECHO, limits: limits(max_concurrent_streams: 2)) do |port|
      sent = sent_after(port, three_requests_two_ended)

      assert_equal [[5, [7].pack("N")]], of_type(sent, :rst)
      assert_equal([1, 3], of_type(sent, :data).map(&:first).sort)
    end
  end

  def test_a_stream_opened_after_goaway_is_refused_at_once
    app = lambda do |_|
      sleep(0.1)
      [200, {}, []]
    end
    h2(app, limits: limits(max_requests: 1)) do |port|
      sent = sent_after(port, frame(:headers, flags: 5, stream: 1, payload: block), unfinished(3))

      assert_equal [[3, [7].pack("N")]], of_type(sent, :rst)
    end
  end

  def test_a_late_window_update_gives_the_connection_no_room
    large = ->(request) { [200, {}, ["x" * Integer(request.path.delete("/"))]] }
    h2(large) do |port|
      sent = sent_after(port, get(1, "/30000"), frame(:window, stream: 1, payload: [30_000].pack("N")),
                        get(3, "/200000"))

      assert_equal(65_535, of_type(sent, :data).sum { |_, payload| payload.bytesize })
    end
  end

  def test_the_client_may_still_write_while_a_connection_closes
    h2(->(_) { [200, { "connection" => "close" }, ["x" * 2_000_000]] }) do |port|
      socket = with_all_the_room(port)
      socket.write(get(1, "/"))
      first = socket.readpartial(1_000)
      socket.write(frame(:ping, payload: "8 bytes!"))
      sleep(0.1)

      assert_operator first.bytesize + socket.read.bytesize, :>, 2_000_000
    end
  end

  def test_a_client_that_waits_to_send_its_body_is_told_to
    h2(ECHO) do |port|
      expect = [%w[expect 100-continue], %w[content-length 2]]
      sent = sent_after(port, frame(:headers, flags: 4, stream: 1, payload: block(*expect, method: "POST")),
                        frame(:data, flags: 1, stream: 1, payload: "hi"))
      decoder = ::HTTP2::Header::Decompressor.new
      statuses = of_type(sent, :headers).map { |_, payload| decoder.decode(payload.dup).first.last }

      assert_equal %w[100 200], statuses
    end
  end

  def test_a_head_request_that_expects_to_be_told_is_answered
    h2(ECHO) do |port|
      head = block(%w[expect 100-continue], method: "HEAD")
      sent = sent_after(port, frame(:headers, flags: 4, stream: 1, payload: head), frame(:data, flags: 1, stream: 1))

      assert_equal 1, of_type(sent, :headers).size
    end
  end

  def test_a_client_silent_for_long_still_gets_all_of_a_closing_response
    h2(->(_) { [200, { "connection" => "close" }, ["x" * 3_000_000]] }) do |port|
      socket = with_all_the_room(port)
      socket.write(get(1, "/"))
      first = socket.readpartial(1_000)
      sleep(1.5)
      socket.write(frame(:window, payload: [1].pack("N")))

      assert_operator first.bytesize + socket.read.bytesize, :>, 3_000_000
    end
  end

  def test_cookies_split_in_many_fields_are_one_header
    app = ->(request) { [200, {}, [request.headers["cookie"]]] }
    h2(app, limits: limits(max_headers: 3)) do |port|
      answer = fetch(port, "/", headers: Array.new(20) { |n| ["cookie", "c#{n}=1"] })

      assert_equal Array.new(20) { |n| "c#{n}=1" }.join("; "), answer.body
    end
  end

  private

  def get(stream, path)
    frame(:headers, flags: 5, stream: stream, payload: block(path: path))
  end

  # A request whose body has not ended.
  def unfinished(stream)
    frame(:headers, flags: 4, stream: stream, payload: block(method: "POST"))
  end

  def three_requests_two_ended
    [1, 3, 5].map { |id| unfinished(id) }.join + [1, 3].map { |id| frame(:data, flags: 1, stream: id) }.join
  end

  # [stream, payload] of each frame of +type+.
  def of_type(frames, type)
    frames.filter_map { |kind, _, stream, payload| [stream, payload] if kind == type }
  end
end
