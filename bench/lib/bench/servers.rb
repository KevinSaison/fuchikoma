# frozen_string_literal: true

require "socket"

module Bench
  # Starts and stops the processes of a run: the upstream and one application.
  module Servers
    module_function

    # Raised when a server does not start.
    class Error < StandardError; end

    def listening?(port)
      TCPSocket.new("127.0.0.1", port).close
      true
    rescue Errno::ECONNREFUSED
      false
    end

    # Runs +command+ in a process group until the block returns, with its output
    # written to +log+. Returns the value of the block.
    def run(port, env, command, log: File::NULL, timeout: 60)
      # A server left over from another run would be measured in place of this one.
      raise Error, "port #{port} is already in use" if listening?(port)

      pid = Process.spawn(env, *command, pgroup: true, in: File::NULL, out: log, err: log)
      begin
        wait_for(port, pid, timeout)
        yield pid
      ensure
        stop(pid)
      end
    end

    def wait_for(port, pid, timeout)
      deadline = now + timeout
      until listening?(port)
        raise Error, "the server stopped before listening on port #{port}" if Process.wait(pid, Process::WNOHANG)
        raise Error, "nothing listens on port #{port} after #{timeout} s" if now > deadline

        sleep 0.1
      end
    end

    # Asks the whole group to stop, and ends it if it has not left after 15 s.
    def stop(pid)
      signal_group("TERM", pid)
      return if exited?(pid, 15)

      signal_group("KILL", pid)
      Process.wait(pid)
    rescue Errno::ECHILD
      # The leader was already collected; make sure nothing of its group is left.
      signal_group("KILL", pid)
    end

    def exited?(pid, seconds)
      deadline = now + seconds
      until Process.wait(pid, Process::WNOHANG)
        return false if now > deadline

        sleep 0.1
      end
      true
    end

    def signal_group(signal, pid)
      Process.kill(signal, -pid)
    rescue Errno::ESRCH
      nil
    end

    def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    # The resident memory in kilobytes of a process and all its descendants, from /proc.
    def rss_kb(pid)
      tree(pid).sum { |id| File.read("/proc/#{id}/status")[/^VmRSS:\s+(\d+)/, 1].to_i }
    rescue Errno::ENOENT, Errno::ESRCH
      0
    end

    # The process and its descendants.
    def tree(pid)
      children = Dir.glob("/proc/[0-9]*/stat").filter_map do |path|
        fields = File.read(path).sub(/\A.*\) /m, "").split
        [File.basename(File.dirname(path)).to_i, fields[1].to_i]
      rescue Errno::ENOENT, Errno::ESRCH
        nil
      end.group_by(&:last)
      found = [pid]
      found.each { |id| found.concat(children.fetch(id, []).map(&:first)) }
      found
    end
  end
end
