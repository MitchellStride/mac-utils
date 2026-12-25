#!/bin/zsh
set -euo pipefail
cd "${0:A:h}/.."
mkdir -p build/module-cache
xcrun clang -O2 -c PulseBar/USBTransport.c -o build/USBTransportTests.o
xcrun swiftc -module-cache-path "$PWD/build/module-cache" -import-objc-header PulseBar/USBTransport.h \
    build/USBTransportTests.o -framework IOKit -framework CoreFoundation \
    PulseBar/{Patterns,Signals,Codex,DotProtocol,DotConnection,DotUSB}.swift \
    PulseBar/Tests/*.swift -o build/PulseBarTests
build/PulseBarTests "$@"
