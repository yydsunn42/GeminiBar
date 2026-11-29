#!/bin/bash
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$DIR/GeminiBar.app"

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

cp "$DIR/Info.plist" "$APP_DIR/Contents/Info.plist"

mkdir -p /tmp/swift-module-cache

swiftc -swift-version 5 -O "$DIR/main.swift" \
  -module-cache-path /tmp/swift-module-cache \
  -framework Cocoa \
  -framework WebKit \
  -framework Carbon \
  -o "$APP_DIR/Contents/MacOS/GeminiBar"

codesign --force --deep --sign - "$APP_DIR"
codesign --verify --verbose "$APP_DIR"

echo "Built: $APP_DIR"
