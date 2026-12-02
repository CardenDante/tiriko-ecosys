FROM hexpm/elixir:1.17.3-erlang-27.1.2-debian-bookworm-20241016-slim
RUN apt-get update && apt-get install -y --no-install-recommends git build-essential inotify-tools ca-certificates curl \
 && rm -rf /var/lib/apt/lists/* \
 && mix local.hex --force && mix local.rebar --force
ENV LANG=C.UTF-8
