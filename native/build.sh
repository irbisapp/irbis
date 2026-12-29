#!/bin/sh
# ./build.sh          build/Nokto.app, the app you use
# ./build.sh driver   build/NoktoDriver.app, the same app plus the test driver (Script.swift, scripted agent). Never for use.
# Uses Xcode without changing your xcode-select setting.
set -e; cd "$(dirname "$0")"; [ -d /Applications/Xcode.app ] && export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
N=Nokto; I=dev.rithik.nokto.native; set -- "$1"; F=""
if [ "$1" = driver ]; then N=NoktoDriver; I=dev.rithik.nokto.driver; F="--scratch-path .build/driver -Xswiftc -DNOKTO_DRIVER"; fi
O=build/$N.app; rm -rf "$O"
swift build -c release --arch arm64 $F; B="$(swift build -c release --arch arm64 $F --show-bin-path)"; A=$O/Contents
mkdir -p "$A/MacOS" "$A/Resources"; cp "$B/Nokto" "$A/MacOS/Nokto"; rm -rf "build/$N.dSYM"; cp -R "$B/Nokto.dSYM" "build/$N.dSYM"; strip -x "$A/MacOS/Nokto"; cp "$B/nokto-keep" "$A/MacOS/nokto-keep"; strip "$A/MacOS/nokto-keep"; codesign --force -s - "$A/MacOS/nokto-keep" 2> /dev/null; cp -R Resources/. "$A/Resources/"; cp Resources/web/tools.js "$A/Resources/chrome/tools.js"
# Sparkle, without what only sandboxed apps and Intel Macs need. Everything inside is signed first, the app last.
W="$A/Frameworks/Sparkle.framework"; mkdir -p "$A/Frameworks"; ditto "$B/Sparkle.framework" "$W"; (cd "$W" && rm -rf XPCServices Headers PrivateHeaders Modules Versions/B/XPCServices Versions/B/Headers Versions/B/PrivateHeaders Versions/B/Modules
for x in Sparkle Autoupdate Updater.app/Contents/MacOS/Updater; do lipo "Versions/B/$x" -thin arm64 -output x.thin && cat x.thin > "Versions/B/$x"; rm -f x.thin; done)
for x in Versions/B/Autoupdate Versions/B/Updater.app ""; do s=$(codesign --force -s - "$W/$x" 2>&1) || { echo "error: $s"; exit 1; }; done
cat > "$A/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict><key>CFBundleName</key><string>$N</string><key>CFBundleExecutable</key><string>Nokto</string><key>CFBundleIdentifier</key><string>$I</string><key>CFBundleIconFile</key><string>AppIcon</string><key>CFBundleIconName</key><string>AppIcon</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>0.6.0</string><key>CFBundleVersion</key><string>15</string><key>LSMinimumSystemVersion</key><string>14.0</string><key>NSHighResolutionCapable</key><true/><key>CFBundleDocumentTypes</key><array><dict><key>CFBundleTypeName</key><string>Folder</string><key>CFBundleTypeRole</key><string>Editor</string><key>LSHandlerRank</key><string>Alternate</string><key>LSItemContentTypes</key><array><string>public.folder</string></array></dict></array><key>NSLocalNetworkUsageDescription</key><string>Programs you run in the terminal may look for other computers on your network.</string><key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/><key>NSAllowsArbitraryLoadsInWebContent</key><true/></dict><key>SUFeedURL</key><string>https://github.com/nokto-app/nokto/releases/latest/download/appcast.xml</string><key>SUPublicEDKey</key><string>6csAbrhBGaihP9JQsMUFoXumJq1cXwfT+MVqLOf6bLY=</string><key>SURequireSignedFeed</key><true/><key>SUVerifyUpdateBeforeExtraction</key><true/><key>SUEnableAutomaticChecks</key><true/><key>SUAllowsAutomaticUpdates</key><false/><key>SUScheduledCheckInterval</key><integer>3600</integer><key>NSPrincipalClass</key><string>NSApplication</string></dict></plist>
P
# The test driver can type, run shell commands and take pictures. If any of it got in, there is no app.
if [ -z "$F" ] && grep -aqE '_TtC5Nokto6Script|_TtC9NoktoCore4Fake|CGWindowListCreateImage' "$A/MacOS/Nokto"; then rm -rf "$O"; echo "error: the test driver is in the release build"; exit 1; fi
s=$(codesign --force -s - "$O" 2>&1) || { echo "error: $s"; exit 1; }; du -sh "$O"
