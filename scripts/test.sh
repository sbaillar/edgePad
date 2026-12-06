#!/bin/bash
# Run EdgePad's gesture tests (Tests/main.swift): builds them with the app's sources and runs
# them. No permissions needed, and nothing is pressed or shown.
set -euo pipefail
cd "$(dirname "$0")/.."
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
sources=()
for f in Sources/EdgePad/*.swift; do [ "$(basename "$f")" = main.swift ] || sources+=("$f"); done
swiftc -parse-as-library -O -o "$out/tests" "${sources[@]}" Tests/main.swift -framework Carbon -framework AppKit -framework ServiceManagement
"$out/tests"
