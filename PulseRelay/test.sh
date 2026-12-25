#!/bin/zsh
set -euo pipefail
cd "${0:A:h}/.."
mkdir -p build/module-cache
xcrun swiftc -module-cache-path "$PWD/build/module-cache" \
    PulseRelay/Activity.swift PulseRelay/SidePulseOutput.swift PulseRelay/Tests/main.swift \
    -o build/PulseRelayTests
build/PulseRelayTests "$@"
