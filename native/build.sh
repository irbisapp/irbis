#!/bin/sh
# Builds build/Cue.app. Uses Xcode without changing your xcode-select setting.
set -e; cd "$(dirname "$0")"; rm -rf build/Cue.app; [ -d /Applications/Xcode.app ] && export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
swift build -c release --arch arm64; B="$(swift build -c release --arch arm64 --show-bin-path)"; A=build/Cue.app/Contents
rm -rf build/Cue.app; mkdir -p "$A/MacOS" "$A/Resources"; cp "$B/Cue" "$A/MacOS/Cue"; strip -x "$A/MacOS/Cue"; cp -R Resources/. "$A/Resources/"
cat > "$A/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict><key>CFBundleName</key><string>Cue</string><key>CFBundleExecutable</key><string>Cue</string><key>CFBundleIdentifier</key><string>dev.rithik.cue.native</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>0.0.1</string><key>CFBundleVersion</key><string>1</string><key>LSMinimumSystemVersion</key><string>14.0</string><key>NSHighResolutionCapable</key><true/><key>NSPrincipalClass</key><string>NSApplication</string></dict></plist>
P
codesign --force -s - build/Cue.app 2>/dev/null; du -sh build/Cue.app
