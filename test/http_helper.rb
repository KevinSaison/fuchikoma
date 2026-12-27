# frozen_string_literal: true

require "stringio"

# Parses requests written as strings.
module HttpHelper
  HTTP = Fuchikoma::Runtime::HTTP

  private

  # The Request with its body, as a Handler would read it.
  def parse(bytes, limits = HTTP::Limits.new)
    reader = HTTP::Reader.new(StringIO.new(bytes.b))
    request = HTTP::Parser.head(reader, limits)
    framing = HTTP::Body.framing(request, limits)
    request.with(body: HTTP::Body.read(reader, framing, limits))
  end

  def status_of(bytes, limits = HTTP::Limits.new)
    parse(bytes, limits)
    :accepted
  rescue HTTP::ParseError => e
    e.status
  end

  def get(*lines, target: "/")
    ["GET #{target} HTTP/1.1", "Host: a", *lines, "", ""].join("\r\n")
  end

  def post(body, *lines)
    ["POST / HTTP/1.1", "Host: a", *lines, "", body].join("\r\n")
  end
end
