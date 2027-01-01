# frozen_string_literal: true

target :lib do
  signature "sig"
  signature "sig_shims"
  check "lib"
  # Test code, which leans on Minitest, not on typed public methods.
  ignore "lib/fuchikoma/runtime/scheduler/contract.rb", "lib/fuchikoma/runtime/scheduler/contract/*.rb"
  library "etc", "http-2", "ipaddr", "socket", "time", "timeout"
end
