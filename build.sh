#!/bin/bash
# Builds "Battery+.app" next to this script.
#   ./build.sh            build the app
#   ./build.sh --test     run the checks instead
#   ./build.sh --package  build, then zip the app into dist/ for a GitHub release
set -euo pipefail
cd "$(dirname "$0")"

if [[ "${1:-}" == "--test" ]]; then
    out=$(mktemp -d)
    trap 'rm -rf "$out"' EXIT
    swiftc -swift-version 5 Sources/Battery.swift Sources/Energy.swift Sources/Sensors.swift Sources/Quit.swift Sources/BatteryIcon.swift Sources/HandDrawnIcon.swift Sources/MenuPosition.swift Sources/LowPower.swift Sources/Permission.swift Sources/ChargeLimit.swift Sources/Health.swift Sources/MenuBarExtras.swift Sources/OriginalIcon.swift Tests/main.swift -o "$out/tests"
    "$out/tests"
    exit
fi

if [[ "$(uname -m)" != "arm64" ]]; then
    echo "Battery+ needs a Mac with Apple silicon." >&2
    exit 1
fi

version="1.0.2"
contents="Battery+.app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources"
cp Icon/AppIcon.icns Setup/setup.html "$contents/Resources/"
objects=$(mktemp -d)
trap 'rm -rf "$objects"' EXIT
clang -arch arm64 -fobjc-arc -O2 -mmacosx-version-min=14.0 -c Sources/SystemBattery.m -o "$objects/SystemBattery.o"
swiftc -swift-version 5 -O -parse-as-library -target "arm64-apple-macosx14.0" \
    -import-objc-header Sources/SystemBattery.h Sources/*.swift "$objects/SystemBattery.o" -o "$contents/MacOS/Battery+"
clang -arch arm64 -fobjc-arc -O2 -mmacosx-version-min=14.0 -framework Foundation Helper/main.m -o "$contents/MacOS/batteryplus-limit"
cat > "$contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
    <key>CFBundleName</key><string>Battery+</string>
    <key>CFBundleIdentifier</key><string>local.batteryplus</string>
    <key>CFBundleExecutable</key><string>Battery+</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$version</string>
    <key>CFBundleVersion</key><string>3</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$contents/MacOS/batteryplus-limit"
codesign --force --sign - "Battery+.app"
echo "Built Battery+.app"

if [[ "${1:-}" == "--package" ]]; then
    mkdir -p dist
    zip="dist/BatteryPlus-$version.zip"
    rm -f "$zip"
    ditto -c -k --norsrc --keepParent "Battery+.app" "$zip"
    # The website downloads this name, so each release needs a copy.
    cp "$zip" dist/BatteryPlus.zip
    echo "Packaged $zip"
fi
