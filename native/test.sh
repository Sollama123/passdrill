#!/bin/bash
# Builds and runs the logic and offscreen UI checks. Shows no window.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
sources=()
for f in *.swift; do [ "$f" = main.swift ] || sources+=("$f"); done
xcrun swiftc -swift-version 5 -warnings-as-errors "${sources[@]}" Tests/main.swift -o .build/tests
.build/tests
