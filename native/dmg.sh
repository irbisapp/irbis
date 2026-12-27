#!/bin/sh
# ./dmg.sh   build/Nokto-VERSION.dmg: a fresh release build, a link to Applications, and a check that the app inside starts on its own.
set -e; cd "$(dirname "$0")"; ./build.sh; V=$(plutil -extract CFBundleShortVersionString raw build/Nokto.app/Contents/Info.plist); D=build/Nokto-$V.dmg
T=$(mktemp -d); M="$T/mount"; trap 'hdiutil detach -quiet "$M" 2>/dev/null || true; rm -rf "$T" 2>/dev/null || { sleep 1; rm -rf "$T"; } || true' EXIT
mkdir "$M" "$T/home"; rm -f "$D"
# dmgbuild writes how the window looks without opening Finder. It stays in .build and is not part of the app.
E=.build/dmgbuild; [ -x $E/bin/dmgbuild ] || { python3 -m venv $E && $E/bin/pip -q --disable-pip-version-check install dmgbuild==2.0.0; }
[ -d /Applications/Xcode.app ] && export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"; xcrun swift Brand/dmg.swift "$T/background.tiff"
$E/bin/dmgbuild -s Brand/dmg.py -D app=build/Nokto.app -D background="$T/background.tiff" Nokto "$D" > "$T/made" 2>&1 || { cat "$T/made"; echo "error: no disk image"; exit 1; }
hdiutil attach -quiet -nobrowse -readonly -mountpoint "$M" "$D"
codesign --verify --deep --strict "$M/Nokto.app"; otool -L "$M/Nokto.app/Contents/MacOS/Nokto" | tail -n +2 | grep -vE '^\s+(/usr/lib/|/System/|@rpath/Sparkle\.framework/)' && { echo "error: the app needs a library that is only on this Mac"; exit 1; }
# Copied out and started with nothing but a home folder, the way another Mac would.
cp -R "$M/Nokto.app" "$T/Nokto.app"; env -i HOME="$T/home" USER="$USER" SHELL=/bin/zsh PATH=/usr/bin:/bin:/usr/sbin:/sbin NOKTO_DATA="$T/data" NOKTO_PROJECT="$T/home" "$T/Nokto.app/Contents/MacOS/Nokto" > "$T/log" 2>&1 & P=$!
sleep 4; kill -0 $P 2>/dev/null || { cat "$T/log"; echo "error: the app from the disk image did not stay open"; exit 1; }; pgrep -P $P > /dev/null || { kill $P; echo "error: it started no shell"; exit 1; }; kill $P; wait $P 2>/dev/null || true
echo "$D $(du -h "$D" | cut -f1), starts on its own"
