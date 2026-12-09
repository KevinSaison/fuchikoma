# frozen_string_literal: true

# One Puma configuration for the three applications that run on Puma.

environment "production"
bind "tcp://#{ENV.fetch("BENCH_HOST")}:#{ENV.fetch("PORT")}"

threads_count = Integer(ENV.fetch("BENCH_THREADS"))
threads threads_count, threads_count

# 0 is Puma's single process mode.
workers_count = Integer(ENV.fetch("BENCH_WORKERS"))
workers(workers_count > 1 ? workers_count : 0)
