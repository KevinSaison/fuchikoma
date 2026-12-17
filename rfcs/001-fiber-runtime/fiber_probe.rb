# frozen_string_literal: false

# fiber_probe.rb: reproduces the observations of RFC 001.
# Usage: ruby fiber_probe.rb    (Linux or macOS, Ruby 3.4 or later, no gem needed)
#
# A minimal IO.select scheduler runs one operation in a fiber while a second
# fiber wakes every 10 ms. If the second fiber keeps ticking, the operation
# yields; if it stops, the operation blocks the whole thread.
# This is a test tool, not a design for the Fuchikoma scheduler.

require "socket"
require "tempfile"
require "timeout"
require "resolv"
require "openssl"
require "zlib"
require "fiddle"
require "tmpdir"
require "rbconfig"

class Probe
  def initialize
    @readers = {}
    @writers = {}
    @timers = {}
    @blocked = {}
    @ready = []
    @lock = Thread::Mutex.new
    @wake_reader, @wake_writer = IO.pipe
  end

  def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  def fiber(&block) = Fiber.new(&block).tap(&:resume)

  def io_wait(io, events, timeout)
    current = Fiber.current
    @readers[io] = current if events.anybits?(IO::READABLE)
    @writers[io] = current if events.anybits?(IO::WRITABLE)
    @timers[current] = now + timeout if timeout
    Fiber.yield
  ensure
    @readers.delete(io)
    @writers.delete(io)
    @timers.delete(Fiber.current)
  end

  def kernel_sleep(duration = nil) = block(:sleep, duration)

  def block(_blocker, timeout = nil)
    current = Fiber.current
    @blocked[current] = true
    @timers[current] = now + timeout if timeout
    Fiber.yield
  ensure
    @blocked.delete(Fiber.current)
    @timers.delete(Fiber.current)
  end

  def unblock(_blocker, fiber)
    @lock.synchronize { @ready << fiber }
    @wake_writer.write_nonblock(".")
  end

  def process_wait(pid, flags) = Thread.new { Process::Status.wait(pid, flags) }.value
  def address_resolve(host) = Thread.new { Resolv.getaddresses(host) }.value
  def io_select(*arguments) = Thread.new { IO.select(*arguments) }.value
  def fiber_interrupt(fiber, exception) = fiber.raise(exception)

  def timeout_after(duration, klass, message)
    current = Fiber.current
    done = false
    timer = Fiber.new do
      kernel_sleep(duration)
      current.raise(klass, message) if !done && current.alive?
    end
    timer.resume
    begin
      yield duration
    ensure
      done = true
      @timers.delete(timer)
      @blocked.delete(timer)
    end
  end

  def run
    while [@readers, @writers, @timers, @blocked, @ready].any? { |set| !set.empty? }
      wait = @timers.values.min
      wait = [wait - now, 0].max if wait
      wait = 0 unless @ready.empty?
      readable, writable = IO.select(@readers.keys + [@wake_reader], @writers.keys, nil, wait)
      readable&.each do |io|
        io == @wake_reader ? io.read_nonblock(1024) : @readers[io]&.resume(IO::READABLE)
      end
      writable&.each { |io| @writers[io]&.resume(IO::WRITABLE) }
      time = now
      @timers.select { |_, at| at <= time }.each_key do |fiber|
        @timers.delete(fiber)
        fiber.resume(false) if fiber.alive?
      end
      @lock.synchronize { @ready.slice!(0..) }.each { |fiber| fiber.resume(true) if fiber.alive? }
    end
  end

  def close = run
end

# Same scheduler, plus the optional hook that moves some core work to a thread.
class OffloadingProbe < Probe
  def blocking_operation_wait(work)
    Thread.new { work.call }.join
  end
end

def probe(name, scheduler = Probe)
  ticks = 0
  outcome = nil
  duration = nil
  Thread.new do
    instance = scheduler.new
    Fiber.set_scheduler(instance)
    done = false
    Fiber.schedule do
      until done
        sleep 0.01
        ticks += 1
      end
    end
    Fiber.schedule do
      started = instance.now
      begin
        yield
        outcome = "completed"
      rescue StandardError => e
        outcome = e.class.name
      end
      duration = instance.now - started
      done = true
    end
  end.join
  printf "%-44s %5.2f s  ticks=%-4d %s\n", name, duration, ticks, outcome
end

def busy(seconds)
  clock = Process::CLOCK_MONOTONIC
  stop = Process.clock_gettime(clock) + seconds
  nil while Process.clock_gettime(clock) < stop
end

# Starts a process that holds an exclusive lock on the file, and returns only once
# it has the lock: a fixed delay would not show that the lock is taken.
def hold_lock(path, seconds)
  script = <<~RUBY
    File.open(ARGV[0]) do |file|
      file.flock(File::LOCK_EX)
      $stdout.puts("locked")
      $stdout.flush
      sleep Float(ARGV[1])
    end
  RUBY
  holder = IO.popen([RbConfig.ruby, "-e", script, path, seconds.to_s])
  raise "the lock holder did not take the lock" unless holder.gets == "locked\n"

  holder
end

usleep = Fiddle::Function.new(Fiddle.dlopen(nil)["usleep"], [Fiddle::TYPE_INT], Fiddle::TYPE_INT)

puts RUBY_DESCRIPTION
puts "(an operation of 0.2 s that yields lets the second fiber tick about 20 times)"

probe("sleep") { sleep 0.2 }
probe("pipe read") do
  reader, writer = IO.pipe
  thread = Thread.new { sleep(0.2) && writer.write("x") && writer.close }
  reader.read
  thread.join
end
probe("TCP connect and read") do
  server = TCPServer.new("127.0.0.1", 0)
  thread = Thread.new do
    client = server.accept
    sleep 0.2
    client.write("y")
    client.close
  end
  TCPSocket.new("127.0.0.1", server.addr[1]).read
  thread.join
end
probe("IO.select") { IO.select([IO.pipe.first], nil, nil, 0.2) }
probe("Process.spawn and wait") { Process.wait(Process.spawn("sleep 0.2")) }
probe("system") { system("sleep 0.2") }
probe("backticks") { `sleep 0.2` }
probe("Mutex held by another thread") do
  mutex = Mutex.new
  locked = Queue.new
  thread = Thread.new { mutex.synchronize { (locked << true) && sleep(0.2) } }
  locked.pop
  mutex.synchronize { nil }
  thread.join
end
probe("Queue#pop fed by a thread") do
  queue = Queue.new
  thread = Thread.new { sleep(0.2) && (queue << 1) }
  queue.pop
  thread.join
end
probe("Thread#join") { Thread.new { sleep 0.2 }.join }
lockfile = Tempfile.new
holder = hold_lock(lockfile.path, 0.2)
probe("File#flock held by another process") do
  File.open(lockfile.path) { |handle| handle.flock(File::LOCK_EX) }
end
holder.close
probe("Timeout.timeout(0.1) around sleep") { Timeout.timeout(0.1) { sleep 1 } }
probe("Timeout.timeout(0.05) around a Ruby loop") { Timeout.timeout(0.05) { busy(0.2) } }
probe("Ruby loop") { busy(0.2) }
probe("Ruby loop in a thread, awaited") { Thread.new { busy(0.2) }.value }
probe("C call that waits (libc usleep)") { usleep.call(200_000) }
probe("same C call in a thread, awaited") { Thread.new { usleep.call(200_000) }.value }
probe("PBKDF2, 600,000 iterations") do
  OpenSSL::KDF.pbkdf2_hmac("p", salt: "s", iterations: 600_000, length: 32, hash: "SHA256")
end
probe("File.open on a FIFO without a writer") do
  Dir.mktmpdir do |dir|
    path = File.join(dir, "fifo")
    File.mkfifo(path)
    thread = Thread.new { sleep(0.2) && File.open(path, "w") { |f| f << "z" } }
    File.open(path, "r", &:read)
    thread.join
  end
end
probe("PBKDF2 in a thread, awaited") do
  Thread.new { OpenSSL::KDF.pbkdf2_hmac("p", salt: "s", iterations: 600_000, length: 32, hash: "SHA256") }.value
end
probe("Ruby loop split with sleep(0)") do
  20.times do
    busy(0.01)
    sleep(0)
  end
end
holder = hold_lock(lockfile.path, 0.2)
probe("File#flock in a thread, awaited") do
  Thread.new { File.open(lockfile.path) { |handle| handle.flock(File::LOCK_EX) } }.value
end
holder.close
class NoTimeoutHookProbe < Probe
  undef_method :timeout_after
end
probe("Timeout around a loop, no timeout_after hook", NoTimeoutHookProbe) { Timeout.timeout(0.05) { busy(0.2) } }
data = Random.bytes(32 << 20)
big = Tempfile.new
big.write("a" * (64 << 20))
big.flush
[Probe, OffloadingProbe].each do |scheduler|
  puts "--- #{scheduler == Probe ? "without" : "with"} the blocking_operation_wait hook"
  probe("Zlib.deflate, 32 MB", scheduler) { Zlib.deflate(data) }
  probe("File.read, 5 times 64 MB", scheduler) { 5.times { File.read(big.path) } }
end

puts "--- context"
Fiber[:id] = "parent"
Fiber.new { Fiber[:id] = "child" }.resume
puts "Fiber[] assigned in a child, seen by the parent: #{Fiber[:id]}"
Fiber[:hash] = { n: 0 }
Fiber.new { Fiber[:hash][:n] += 1 }.resume
puts "mutable value in Fiber[] after a child changed it: #{Fiber[:hash]}"
puts "Fiber[] in a new thread: #{Thread.new { Fiber[:id] }.value.inspect}"
Thread.current[:key] = 1
puts "Thread.current[] in another fiber: #{Fiber.new { Thread.current[:key] }.resume.inspect}"
Thread.current.thread_variable_set(:key, 1)
puts "thread variable in another fiber: #{Fiber.new { Thread.current.thread_variable_get(:key) }.resume.inspect}"
mutex = Mutex.new
mutex.lock
puts "Mutex locked here, owned? in another fiber: #{Fiber.new { mutex.owned? }.resume}"
mutex.unlock
class CountingProbe < OffloadingProbe
  @calls = 0
  class << self
    attr_accessor :calls
  end
  def blocking_operation_wait(work)
    self.class.calls += 1
    super
  end
end
Thread.new do
  Fiber.set_scheduler(CountingProbe.new)
  Fiber.schedule do
    handle = File.open(big.path)
    opened = CountingProbe.calls
    handle.read
    puts "blocking_operation_wait calls: open=#{opened}, read=#{CountingProbe.calls - opened}"
    handle.close
  end
end.join
log = []
Thread.new do
  Fiber.set_scheduler(Probe.new)
  sleeper = Fiber.schedule do
    sleep 5
  rescue RuntimeError => e
    log << "rescued #{e.message}"
  ensure
    log << "ensure ran"
  end
  Fiber.schedule do
    sleep 0.05
    sleeper.raise(RuntimeError, "cancel")
  end
end.join
puts "Fiber#raise on a sleeping fiber: #{log.join(", ")}"
