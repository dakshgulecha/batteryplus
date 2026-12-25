#!/bin/bash
# Redraws Icon/AppIcon.icns from Icon/icon.svg.
set -euo pipefail
cd "$(dirname "$0")"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/AppIcon.iconset"
swiftc main.swift -o "$work/draw"
"$work/draw" icon.svg "$work/AppIcon.iconset"
iconutil -c icns "$work/AppIcon.iconset" -o AppIcon.icns
