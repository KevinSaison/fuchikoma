# frozen_string_literal: true

require "test_helper"
require "fuchikoma"
require "h2_helper"

class H2Test < Minitest::Test
  include H2Helper

  def test_a_request_is_answered
    h2(ECHO) do |port|
      answer = fetch(port, "/p?q=1", method: "POST", body: "hi")

      assert_equal 200, answer.status
      assert_equal "POST /p 2 hi", answer.body
      assert_equal answer.body.bytesize.to_s, answer.headers["content-length"]
    end
  end

  # The tests below wait for what they need, not for some time: a request that is
  # never answered fails them after the time limit of the server.
  def test_a_slow_request_does_not_hold_back_the_next_one
    finished = []
    app = lambda do |request|
      sleep(0.005) while request.path == "/slow" && finished.empty?
      finished << request.path
      [204, {}, []]
    end
    h2(app) { |port| fetch_all(port, ["/slow", "/fast"]) }

    assert_equal ["/fast", "/slow"], finished
  end

  def test_many_requests_wait_at_the_same_time
    waiting = []
    app = lambda do |request|
      waiting << request.path
      # None is answered before all of them are there.
      sleep(0.005) while waiting.size < 20
      [204, {}, []]
    end
    h2(app) do |port|
      assert_equal [204] * 20, fetch_all(port, Array.new(20) { |n| "/#{n}" }).map(&:status)
    end
  end

  def test_a_large_response_arrives_whole_through_a_small_window
    content = Array.new(30_000) { |n| "#{n};" }.join.b
    h2(->(_) { [200, {}, [content]] }) do |port|
      answers = fetch_all(port, ["/a", "/b", "/c"], settings_initial_window_size: 1_000)

      answers.each { |answer| assert_equal content, answer.body }
    end
  end

  def test_head_has_the_length_and_no_body
    h2(->(_) { [200, {}, ["Hello"]] }) do |port|
      answer = fetch(port, "/", method: "HEAD")

      assert_equal "5", answer.headers["content-length"]
      assert_empty answer.body
    end
  end

  def test_an_error_of_the_application_is_answered_and_stops_nothing_else
    app = ->(request) { request.path == "/bad" ? raise(KeyError) : [200, {}, ["ok"]] }
    failures = h2(app) do |port|
      assert_equal [500, 200], fetch_all(port, ["/bad", "/good"]).map(&:status)
    end

    assert_equal [["request", KeyError]], failures
  end

  def test_headers_about_an_http1_connection_are_not_sent
    headers = { "Connection" => "keep-alive", "keep-alive" => "5", "upgrade" => "x", "set-cookie" => %w[a=1 b=2] }
    h2(->(_) { [200, headers, []] }) do |port|
      sent = sent_after(port, frame(:headers, flags: 5, stream: 1, payload: block))

      assert_equal %w[:status set-cookie set-cookie date content-length], names_in(sent)
    end
  end

  def test_the_preface_may_come_in_pieces
    h2(ECHO) do |port|
      socket = connect(port)
      socket.write(PREFACE.byteslice(0, 1))
      sleep(0.02)
      socket.write(PREFACE.byteslice(1, 30), frame(:settings), frame(:headers, flags: 5, stream: 1, payload: block))
      sleep(0.05)
      socket.close_write

      assert_equal "GET / 2 ", frames_from(socket).find { |type, *| type == :data }.last
    end
  end

  def test_with_http2_off_the_preface_is_refused_as_a_version
    h2(ECHO, limits: limits(http2: false)) do |port|
      socket = connect(port)
      socket.write(PREFACE)

      assert socket.read.start_with?("HTTP/1.1 505 ")
    end
  end

  def test_the_rack_adapter_says_it_is_http2
    rack = lambda do |env|
      [200, { "content-type" => "text/plain" }, ["#{env["SERVER_PROTOCOL"]} #{env["HTTP_HOST"]}"]]
    end
    require "rack/lint"
    h2(Fuchikoma::Runtime::HTTP::RackAdapter.new(Rack::Lint.new(rack))) do |port|
      assert_equal "HTTP/2 a", fetch(port, "/").body
    end
  end

  private

  def names_in(frames)
    block = frames.find { |type, *| type == :headers }.last
    ::HTTP2::Header::Decompressor.new.decode(block.dup).map(&:first)
  end
end
