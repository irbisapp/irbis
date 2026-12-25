#!/bin/sh
# ./build.sh          build/Cue.app, the app you use
# ./build.sh driver   build/CueDriver.app, the same app plus the test driver (Script.swift, scripted agent). Never for use.
# Uses Xcode without changing your xcode-select setting.
set -e; cd "$(dirname "$0")"; [ -d /Applications/Xcode.app ] && export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
N=Cue; I=dev.rithik.cue.native; set -- "$1"; F=""
if [ "$1" = driver ]; then N=CueDriver; I=dev.rithik.cue.driver; F="--scratch-path .build/driver -Xswiftc -DCUE_DRIVER"; fi
O=build/$N.app; rm -rf "$O"
swift build -c release --arch arm64 $F; B="$(swift build -c release --arch arm64 $F --show-bin-path)"; A=$O/Contents
mkdir -p "$A/MacOS" "$A/Resources"; cp "$B/Cue" "$A/MacOS/Cue"; strip -x "$A/MacOS/Cue"; cp -R Resources/. "$A/Resources/"
cat > "$A/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict><key>CFBundleName</key><string>$N</string><key>CFBundleExecutable</key><string>Cue</string><key>CFBundleIdentifier</key><string>$I</string><key>CFBundleIconFile</key><string>AppIcon</string><key>CFBundleIconName</key><string>AppIcon</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>0.0.1</string><key>CFBundleVersion</key><string>1</string><key>LSMinimumSystemVersion</key><string>14.0</string><key>NSHighResolutionCapable</key><true/><key>NSPrincipalClass</key><string>NSApplication</string></dict></plist>
P
# The test driver can type, run shell commands and take pictures. If any of it got in, there is no app.
if [ -z "$F" ] && grep -aqE '_TtC3Cue6Script|_TtC7CueCore4Fake|CGWindowListCreateImage' "$A/MacOS/Cue"; then rm -rf "$O"; echo "error: the test driver is in the release build"; exit 1; fi
s=$(codesign --force -s - "$O" 2>&1) || { echo "error: $s"; exit 1; }; du -sh "$O"
