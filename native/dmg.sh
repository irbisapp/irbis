#!/bin/sh
# ./dmg.sh   build/Nokto-VERSION.dmg: a fresh release build, a link to Applications, and a check that the app inside starts on its own.
set -e; cd "$(dirname "$0")"; ./build.sh; V=$(plutil -extract CFBundleShortVersionString raw build/Nokto.app/Contents/Info.plist); D=build/Nokto-$V.dmg
T=$(mktemp -d); M="$T/mount"; trap 'hdiutil detach -quiet "$M" 2>/dev/null || true; rm -rf "$T"' EXIT
mkdir "$T/in" "$M" "$T/home"; cp -R build/Nokto.app "$T/in/"; ln -s /Applications "$T/in/Applications"; rm -f "$D"
hdiutil create -quiet -volname Nokto -srcfolder "$T/in" -format ULFO "$D"; hdiutil attach -quiet -nobrowse -readonly -mountpoint "$M" "$D"
codesign --verify --deep --strict "$M/Nokto.app"; otool -L "$M/Nokto.app/Contents/MacOS/Nokto" | tail -n +2 | grep -vE '^\s+(/usr/lib|/System)/' && { echo "error: the app needs a library that is only on this Mac"; exit 1; }
# Copied out and started with nothing but a home folder, the way another Mac would.
cp -R "$M/Nokto.app" "$T/Nokto.app"; env -i HOME="$T/home" USER="$USER" SHELL=/bin/zsh PATH=/usr/bin:/bin:/usr/sbin:/sbin NOKTO_DATA="$T/data" NOKTO_PROJECT="$T/home" "$T/Nokto.app/Contents/MacOS/Nokto" > "$T/log" 2>&1 & P=$!
sleep 4; kill -0 $P 2>/dev/null || { cat "$T/log"; echo "error: the app from the disk image did not stay open"; exit 1; }; pgrep -P $P > /dev/null || { kill $P; echo "error: it started no shell"; exit 1; }; kill $P; wait $P 2>/dev/null || true
echo "$D $(du -h "$D" | cut -f1), starts on its own"
