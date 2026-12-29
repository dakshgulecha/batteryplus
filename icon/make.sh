#!/bin/bash
# Redraws icon/app_icon.icns from icon/icon.svg.
set -euo pipefail
cd "$(dirname "$0")"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/app_icon.iconset"
swiftc main.swift -o "$work/draw"
"$work/draw" icon.svg "$work/app_icon.iconset"
iconutil -c icns "$work/app_icon.iconset" -o app_icon.icns
