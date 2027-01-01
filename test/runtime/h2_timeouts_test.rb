# frozen_string_literal: true

require "test_helper"
require "fuchikoma"
require "h2_helper"

class H2TimeoutsTest < Minitest::Test
  include H2Helper

  def test_a_body_that_takes_too_long_is_answered_with_request_timeout
    h2(ECHO, limits: limits(body_timeout: 0.05)) do |port|
      http = client(port)
      _, answer = http.request("/", method: "POST", body: "a", finish: false)
      http.read_until { answer.done }

      assert_equal 408, answer.status
    end
  end

  def test_an_idle_connection_is_closed_with_goaway
    h2(ECHO, limits: limits(idle_timeout: 0.05)) do |port|
      assert_equal 0, goaway_from(raw(port))
    end
  end

  def test_a_silent_connection_waits_one_idle_time
    h2(ECHO, limits: limits(idle_timeout: 0.3)) do |port|
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      connect(port).read

      assert_in_delta 0.3, Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, 0.2
    end
  end

  def test_a_request_longer_than_the_idle_timeout_is_answered
    app = lambda do |_|
      sleep(0.2)
      [200, {}, ["late"]]
    end
    h2(app, limits: limits(idle_timeout: 0.05)) do |port|
      http = client(port)
      _, answer = http.request("/")
      http.read_until { false }

      assert_equal "late", answer.body
    end
  end

  def test_a_preface_or_header_block_that_does_not_end_is_cut_off
    h2(ECHO, limits: limits(header_timeout: 0.05)) do |port|
      silent = connect(port)
      silent.write(PREFACE)
      open_block = raw(port)
      open_block.write(frame(:headers, stream: 1))

      assert_equal([PROTOCOL_ERROR] * 2, [silent, open_block].map { |socket| goaway_from(socket) })
    end
  end

  def test_a_response_the_client_gives_no_room_for_is_reset
    h2(->(_) { [200, {}, ["z" * 1_000]] }, limits: limits(write_timeout: 0.05)) do |port|
      answer = fetch(port, "/", settings_initial_window_size: 0)

      assert_equal :cancel, answer.reset
      assert_empty answer.body
    end
  end

  def test_a_client_that_does_not_read_is_dropped
    large = "z" * 30_000_000
    h2(->(_) { [200, {}, [large]] }, limits: limits(write_timeout: 0.1)) do |port|
      socket = with_all_the_room(port)
      socket.write(frame(:headers, flags: 5, stream: 1, payload: block))
      sleep(0.5)

      assert_operator socket.read.bytesize, :<, large.bytesize
    end
  end
end
