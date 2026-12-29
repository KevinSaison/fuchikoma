# syntax=docker/dockerfile:1
#
# The benchmark environment: Ruby, wrk, the gems of the applications and the
# sources of Fuchikoma. Build from the repository root, or use compose.yml:
#   docker build -f bench/docker/Dockerfile -t fuchikoma-bench .
#
# The base image is pinned by tag, not by digest, so a rebuild can change the
# operating system packages. results.json records the Ruby and wrk versions.

ARG RUBY_VERSION=4.0.10

FROM ruby:${RUBY_VERSION}-slim-bookworm AS wrk
ARG WRK_VERSION=4.2.0
# wrk builds its own LuaJIT and OpenSSL, which need unzip and perl.
RUN apt-get update \
 && apt-get install -y --no-install-recommends build-essential ca-certificates git perl unzip \
 && rm -rf /var/lib/apt/lists/*
RUN git clone --quiet --depth 1 --branch "${WRK_VERSION}" https://github.com/wg/wrk /wrk \
 && make -C /wrk -j"$(nproc)"

FROM ruby:${RUBY_VERSION}-slim-bookworm
# build-essential compiles the native extensions of Puma, nio4r, Iodine and
# io-event.
RUN apt-get update \
 && apt-get install -y --no-install-recommends build-essential \
 && rm -rf /var/lib/apt/lists/*
COPY --from=wrk /wrk/wrk /usr/local/bin/wrk
WORKDIR /fuchikoma
COPY bench ./bench
# What the fuchikoma application loads, by a path in its Gemfile.
COPY fuchikoma.gemspec ./
COPY lib ./lib
RUN for app in rails rage roda hanami fuchikoma; do \
      BUNDLE_GEMFILE="bench/apps/${app}/Gemfile" bundle install --jobs 4 || exit 1; \
    done
ENV WRK=/usr/local/bin/wrk
# Arguments given to `docker run` or `docker compose run` are options of bench/bin/run.
ENTRYPOINT ["ruby", "bench/bin/run"]
