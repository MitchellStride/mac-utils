#!/bin/zsh
set -euo pipefail
cd "${0:A:h}/.."
mkdir -p build/module-cache
xcrun swiftc -module-cache-path "$PWD/build/module-cache" PulseBar/{Patterns,Signals,Codex}.swift \
    PulseBar/Tests/main.swift -o build/PulseBarTests
build/PulseBarTests "$@"
