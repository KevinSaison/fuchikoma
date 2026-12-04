require "openssl"; require "json"; require "time"
module Sidecar
  module Reader
    MAX = 4096
    Keys = Data.define(:signed, :encrypted)
    REASONS = %i[missing size format signature purpose expired decrypt].freeze
    Result = Data.define(:value, :reason)
    def self.b64(s)
      raise ArgumentError unless s.is_a?(String) && s.match?(/\A[A-Za-z0-9+\/]*={0,2}\z/)
      s.unpack1("m0")
    end
    def self.json(s) = JSON.parse(s, max_nesting: 8, create_additions: false, allow_nan: false)
    def self.envelope(env, purpose, now)
      return Result.new(nil, :format) unless env.is_a?(Hash) && env["_rails"].is_a?(Hash)
      e = env["_rails"]
      return Result.new(nil, :purpose) unless e["pur"] == purpose
      if e["exp"]
        exp = (Time.iso8601(e["exp"]) rescue (return Result.new(nil, :format)))
        return Result.new(nil, :expired) if now >= exp
      end
      return Result.new(nil, :format) unless e["message"].is_a?(String)
      Result.new(json(b64(e["message"])), nil)
    rescue ArgumentError, JSON::ParserError, EncodingError
      Result.new(nil, :format)
    end
    def self.signed(cookie, name, keys, digest: "SHA1", now: Time.now)
      return Result.new(nil, :missing) if cookie.nil? || cookie.empty?
      return Result.new(nil, :size) if cookie.bytesize > MAX
      data, sig = cookie.split("--", 2)
      return Result.new(nil, :format) unless data && sig && sig.match?(/\A[0-9a-f]+\z/)
      Array(keys).each do |k|
        mac = OpenSSL::HMAC.hexdigest(digest, k.signed, data)
        next unless mac.bytesize == sig.bytesize && OpenSSL.fixed_length_secure_compare(mac, sig)
        return envelope(json(b64(data)), "cookie.#{name}", now)
      end
      Result.new(nil, :signature)
    rescue ArgumentError, JSON::ParserError, EncodingError
      Result.new(nil, :format)
    end
    def self.encrypted(cookie, name, keys, now: Time.now)
      return Result.new(nil, :missing) if cookie.nil? || cookie.empty?
      return Result.new(nil, :size) if cookie.bytesize > MAX
      parts = cookie.split("--", 4)
      return Result.new(nil, :format) unless parts.size == 3
      d, iv, tag = parts.map { b64(_1) }
      return Result.new(nil, :format) unless iv.bytesize == 12 && tag.bytesize == 16
      Array(keys).each do |k|
        c = OpenSSL::Cipher.new("aes-256-gcm").decrypt
        c.key = k.encrypted; c.iv = iv; c.auth_tag = tag; c.auth_data = ""
        plain = begin; c.update(d) + c.final; rescue OpenSSL::Cipher::CipherError; next; end
        return envelope(json(plain), "cookie.#{name}", now)
      end
      Result.new(nil, :decrypt)
    rescue ArgumentError, JSON::ParserError, EncodingError
      Result.new(nil, :format)
    end
  end
end
