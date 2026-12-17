# Development image for Fuchikoma. It is not meant for production.
#
# The tag follows .ruby-version; test/devcontainer_test.rb checks that they
# agree. The full Debian image already has Git and a C toolchain, which some
# development gems need to build native extensions. jq is added because the
# test of the benchmark result store is skipped without it.
FROM ruby:4.0.10-trixie

RUN apt-get update \
  && apt-get install -y --no-install-recommends jq \
  && rm -rf /var/lib/apt/lists/*

# Work as an ordinary user. On Linux, pass --build-arg USER_ID="$(id -u)" so
# that files written to the mounted checkout keep your ownership. Dev container
# tools adjust the ID themselves.
ARG USER_ID=1000
RUN useradd --no-log-init --create-home --shell /bin/bash --uid "$USER_ID" dev
USER dev

WORKDIR /workspace
