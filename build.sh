#!/bin/bash
# Builds "Battery+.app" next to this script.
#   ./build.sh            build the app
#   ./build.sh --test     run the checks instead
#   ./build.sh --package  build, then zip the app into dist/ for a GitHub release
set -euo pipefail
cd "$(dirname "$0")"

version="1.0.3"
build_number="4"
app="Battery+.app"
contents="$app/Contents"
option="${1:-}"

if [[ "$(uname -m)" != "arm64" ]]; then
    echo "Battery+ needs a Mac with Apple silicon." >&2
    exit 1
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

compile_c() {
    clang -arch arm64 -fobjc-arc -O2 -mmacosx-version-min=14.0 "$@"
}

compile_swift() {
    swiftc -swift-version 5 -target arm64-apple-macosx14.0 \
        -import-objc-header sources/system_battery.h "$work/system_battery.o" "$@"
}

compile_c -c sources/system_battery.m -o "$work/system_battery.o"

if [[ "$option" == "--test" ]]; then
    # Everything but app.swift, because the tests have their own starting point.
    sources=(sources/*.swift)
    compile_swift "${sources[@]/sources\/app.swift/tests/main.swift}" -o "$work/tests"
    "$work/tests"
    exit
fi

rm -rf "$app"
mkdir -p "$contents/MacOS" "$contents/Resources"
cp icon/app_icon.icns setup/* "$contents/Resources/"
compile_swift -O -parse-as-library sources/*.swift -o "$contents/MacOS/Battery+"
compile_c -framework Foundation helper/main.m -o "$contents/MacOS/batteryplus-limit"

cat > "$contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>Battery+</string>
    <key>CFBundleIdentifier</key>
    <string>local.batteryplus</string>
    <key>CFBundleExecutable</key>
    <string>Battery+</string>
    <key>CFBundleIconFile</key>
    <string>app_icon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$version</string>
    <key>CFBundleVersion</key>
    <string>$build_number</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
</dict>
</plist>
PLIST

codesign --force --sign - "$contents/MacOS/batteryplus-limit"
codesign --force --sign - "$app"
echo "Built $app"

if [[ "$option" == "--package" ]]; then
    zip="dist/BatteryPlus-$version.zip"
    mkdir -p dist
    rm -f "$zip"
    ditto -c -k --norsrc --keepParent "$app" "$zip"
    # The website downloads this name, so each release needs a copy.
    cp "$zip" dist/BatteryPlus.zip
    echo "Packaged $zip"
fi
