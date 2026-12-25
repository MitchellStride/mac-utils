#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"

build_app() {
    local project="$1" name="$2" archive="$3"
    local app="$PWD/build/$name.app"
    mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$PWD/build/module-cache"
    cp "$project/AppIcon.icns" "$app/Contents/Resources/AppIcon.icns"
    cp "$project/Info.plist" "$app/Contents/Info.plist"
    local -a extra=()
    if [[ "$project" == PulseBar ]]; then
        xcrun clang -O2 -target arm64-apple-macos13.0 -c PulseBar/USBTransport.c -o build/USBTransport.o
        extra=(-import-objc-header PulseBar/USBTransport.h build/USBTransport.o -framework IOKit -framework CoreFoundation)
    fi
    xcrun swiftc -O -target arm64-apple-macos13.0 -module-cache-path "$PWD/build/module-cache" \
        "${extra[@]}" "$project"/*.swift -o "$app/Contents/MacOS/$project"
    codesign --force --sign - "$app"
    codesign --verify --strict "$app"
    plutil -lint "$app/Contents/Info.plist"
    ditto -c -k --sequesterRsrc --keepParent "$app" "$PWD/build/$archive"
    echo "Built: $app"
}

build_app FunctionKeys "Function Keys" Function-Keys-Apple-Silicon.zip
build_app PixelShift PixelShift PixelShift-Apple-Silicon.zip
build_app PulseBar PulseBar PulseBar-Apple-Silicon.zip
