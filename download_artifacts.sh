#!/usr/bin/env bash
set -e

cd "$(dirname "$0")"
exec elixir generate_toolchains.exs --artifacts "$@"
