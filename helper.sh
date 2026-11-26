#!/bin/bash
# Compile helper.swift into Alfred's cache when needed, then run it.
# Compiling takes a few seconds, and only happens on first use and after changes.

source_file="$(dirname "$0")/helper.swift"
cache="${alfred_workflow_cache:-${TMPDIR:-/tmp}/default-program}"
binary="$cache/helper"

if [[ ! -x "$binary" || "$source_file" -nt "$binary" ]]; then
  mkdir -p "$cache"
  if ! xcrun swiftc -O "$source_file" -o "$binary.$$" >&2; then
    echo '{"items":[{"title":"Could not build the helper","subtitle":"Install the Command Line Tools: xcode-select --install","valid":false}]}'
    exit 0
  fi
  mv -f "$binary.$$" "$binary"
fi

exec "$binary" "$@"
