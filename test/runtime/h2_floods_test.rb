# frozen_string_literal: true

require "test_helper"
require "fuchikoma"
require "h2_helper"

# What one client can make an HTTP/2 connection spend.
class H2FloodsTest < Minitest::Test
  include H2Helper

  def test_the_client_cannot_raise_the_limit_of_header_bytes
    encoder = ::HTTP2::Header::Compressor.new
    pairs = [*PSEUDO, ["x-big", "v" * 3_000]]
    one = frame(:headers, flags: 5, stream: 1, payload: encoder.encode(pairs))
    many = frame(:headers, flags: 5, stream: 3, payload: encoder.encode(pairs + (pairs.last(1) * 100)))

    assert_equal PROTOCOL_ERROR, refusal_of(one + many, settings: [6, (2**31) - 1].pack("nN"))
  end

  def test_empty_continuation_frames_are_bounded
    bytes = frame(:headers, flags: 1, stream: 1) + (frame(:continuation, stream: 1) * 100)

    assert_equal CALM, refusal_of(bytes)
  end

  def test_a_header_block_is_bounded_on_the_wire
    bytes = frame(:headers, flags: 1, stream: 1, payload: "a" * 16_000) +
            (frame(:continuation, stream: 1, payload: "a" * 16_000) * 3)

    assert_equal CALM, refusal_of(bytes)
  end

  def test_a_frame_above_the_size_is_refused_before_it_is_read
    assert_equal FRAME_SIZE_ERROR, refusal_of([1, 0, 0, 0, 1].pack("CnCCN"))
  end

  def test_frames_that_carry_nothing_are_bounded
    [frame(:ping, payload: "8 bytes!"), frame(:settings), frame(20),
     frame(:priority, stream: 3, payload: [0, 16].pack("NC"))].each do |one|
      assert_equal CALM, refusal_of(one * 1_100)
    end
  end

  def test_only_the_last_value_of_each_known_setting_reaches_the_library
    sent = [[4, 1], [1, 100_000], [4, 2], [99, 3], [6, 5], [3, 7]].map { |pair| pair.pack("nN") }.join
    settings = HTTP::H2::Frame.new(type: 4, flags: 0, stream: 0, bytes: frame(:settings, payload: sent))

    assert_equal [4, 2, 3, 7], HTTP::H2::ClientSettings.filter(settings).payload.unpack("nNnN")
  end

  def test_a_frame_that_does_not_belong_in_a_header_block_is_refused
    bytes = frame(:headers, flags: 1, stream: 1) + frame(:priority, stream: 3, payload: [0, 16].pack("NC"))

    assert_equal PROTOCOL_ERROR, refusal_of(bytes)
  end

  def test_streams_opened_and_reset_at_once_end_the_connection
    started = []
    app = lambda do |request|
      started << request.path
      sleep(1)
      [200, {}, []]
    end

    assert_equal CALM, refusal_of(opened_and_reset(200), app: app)
    assert_operator started.size, :<=, 101
  end

  def test_a_request_above_the_concurrent_streams_is_refused
    h2(slow_to_cancel, limits: limits(max_concurrent_streams: 1)) do |port|
      sent = sent_after(port, frame(:headers, flags: 5, stream: 1, payload: block),
                        frame(:rst, stream: 1, payload: [8].pack("N")),
                        frame(:headers, flags: 5, stream: 3, payload: block))
      reset = sent.find { |type, _, stream,| type == :rst && stream == 3 }

      assert_equal [7].pack("N"), reset&.last
    end
  end

  private

  # A request that ignores its cancel for a while still counts.
  def slow_to_cancel
    lambda do |_|
      sleep(5)
      [200, {}, []]
    ensure
      sleep(0.1)
    end
  end

  def opened_and_reset(times)
    encoder = ::HTTP2::Header::Compressor.new
    Array.new(times) do |n|
      id = (2 * n) + 1
      frame(:headers, flags: 5, stream: id, payload: encoder.encode(PSEUDO)) +
        frame(:rst, stream: id, payload: [8].pack("N"))
    end.join
  end
end
