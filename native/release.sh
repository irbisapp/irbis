#!/bin/bash
# ./release.sh prepare 0.1.6 notes.md   sets the version, runs every test, makes the disk image, signs it and the list of versions. Nothing leaves this Mac.
# ./release.sh publish 0.1.6            shows what goes out, asks, then pushes, publishes on GitHub, and compares what the public gets.
# It builds in a copy (.build/box), so a Irbis you have open from build/ is left alone. The first signing asks for your Keychain.
set -euo pipefail; cd "$(dirname "$0")"; ROOT=$(cd .. && pwd); BOX=$PWD/.build/box; OUT=$PWD/.build/release-out; REPO=nokto-app/irbis; TAP=nokto-app/homebrew-tap; V=${2:-}
die() { echo "error: $*" >&2; exit 1; }; TOOL=$BOX/native/.build/artifacts/native/Sparkle/bin/sign_update; SITE=https://github.com/$REPO/releases
[[ $V =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "usage: ./release.sh prepare|publish VERSION [notes.md]"; D=$OUT/Irbis-$V.dmg
sha() { shasum -a 256 "$1" | cut -d' ' -f1; }
case ${1:-} in
prepare)
  N=${3:-}; [ -s "$N" ] || die "give a file with the release notes"; N=$(cd "$(dirname "$N")" && pwd)/$(basename "$N")
  [ -z "$(git status --porcelain)" ] || die "commit your changes first"; [ "$(git branch --show-current)" = main ] || die "not on main"
  [ -z "$(git ls-remote --tags origin "v$V")" ] || die "$V is already out"
  OLD=$(sed -nE 's/.*CFBundleShortVersionString<\/key><string>([0-9.]+)<.*/\1/p' build.sh); B=$(sed -nE 's/.*CFBundleVersion<\/key><string>([0-9]+)<.*/\1/p' build.sh)
  if [ "$OLD" != "$V" ]; then
    [ "$(printf '%s\n%s\n' "$OLD" "$V" | sort -V | tail -1)" = "$V" ] || die "$V is older than $OLD"; B=$((B + 1))
    sed -i '' -E "s/(CFBundleShortVersionString<\/key><string>)[0-9.]+/\1$V/; s/(CFBundleVersion<\/key><string>)[0-9]+/\1$B/" build.sh; sed -i '' "s/\"version\": \"$OLD\"/\"version\": \"$V\"/" Resources/chrome/manifest.json
    git -c user.name="$(git log -1 --format=%an)" -c user.email="$(git log -1 --format=%ae)" commit -qam "Irbis $V"
  fi
  mkdir -p "$BOX" "$OUT"; rm -rf "$BOX.new"; mkdir "$BOX.new"; git -C "$ROOT" archive HEAD native relay tests | tar -x -C "$BOX.new"
  rsync -a --checksum --delete --exclude native/.build --exclude native/build --exclude node_modules "$BOX.new/" "$BOX/"; rm -rf "$BOX.new"
  echo "Building and testing"; "$BOX/native/test.sh" | grep -v ^pass || die "the tests failed"
  export NOKTO_APP=$BOX/native/build/IrbisDriver.app SPARKLE_BIN=${TOOL%/*}; bad=
  # The four do not depend on each other.
  for t in noise phone relay update; do node "$ROOT/tests/$t.mjs" "$OUT/shots-$t" > "$OUT/$t.log" 2>&1 & eval "p_$t=$!"; done
  for t in noise phone relay update; do p=p_$t; if wait "${!p}"; then echo "$t: good"; else echo "$t: FAILED, see $OUT/$t.log"; bad=1; fi; done; [ -z "$bad" ] || die "nothing was signed"
  "$BOX/native/dmg.sh" > "$OUT/dmg.log" 2>&1 || { tail -5 "$OUT/dmg.log"; die "no disk image"; }; tail -1 "$OUT/dmg.log"; cp "$BOX/native/build/Irbis-$V.dmg" "$D"; cp "$D" "$OUT/Irbis.dmg"; cp "$D" "$OUT/Nokto.dmg" # links from before the new name
  # The names of the functions, which the app itself does not have. where.sh reads a crash report with them. They hold folder names of this Mac, so they stay here.
  rm -rf "$OUT/Irbis-$V.dSYM"; cp -R "$BOX/native/build/Irbis.dSYM" "$OUT/Irbis-$V.dSYM"
  echo "Signing. If macOS asks for your Keychain, press Always Allow."; SIG=$("$TOOL" --account nokto "$D")
  cat > "$OUT/appcast.xml" <<X
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel><title>Irbis</title><item><title>$V</title><pubDate>$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')</pubDate><link>$SITE/tag/v$V</link><sparkle:version>$B</sparkle:version><sparkle:shortVersionString>$V</sparkle:shortVersionString><sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion><enclosure url="$SITE/download/v$V/Irbis-$V.dmg" $SIG type="application/octet-stream"/></item></channel></rss>
X
  "$TOOL" --account nokto "$OUT/appcast.xml" > /dev/null; "$TOOL" --account nokto --verify "$OUT/appcast.xml"
  { cat "$N"; printf '\nSHA-256: `%s`\n' "$(sha "$D")"; } > "$OUT/notes.md"; git rev-parse HEAD > "$OUT/commit"; echo "Ready. Nothing is public yet. Next: ./release.sh publish $V" ;;
publish)
  [ -f "$D" ] && [ -f "$OUT/appcast.xml" ] && [ -d "$OUT/Irbis-$V.dSYM" ] || die "prepare $V first"; grep -q "<title>$V</title>" "$OUT/appcast.xml" || die "the list is for another version"; [ "$(cat "$OUT/commit")" = "$(git rev-parse HEAD)" ] || die "there are new commits, prepare again"
  cat "$OUT/notes.md"; git log --oneline origin/main..HEAD; if [ "${3:-}" != --yes ]; then read -r -p "Push and publish Irbis $V for everyone? Type $V: " a; [ "$a" = "$V" ] || die "nothing was published"; fi
  git push -q origin main; gh release create "v$V" "$D" "$OUT/Irbis.dmg" "$OUT/Nokto.dmg" "$OUT/appcast.xml" --repo $REPO --target "$(cat "$OUT/commit")" --title "Irbis $V" --notes-file "$OUT/notes.md" --latest
  T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; for i in 1 2 3 4 5 6; do curl -sfL -o "$T/appcast.xml" $SITE/latest/download/appcast.xml && cmp -s "$T/appcast.xml" "$OUT/appcast.xml" && break; sleep 5; done
  curl -sfL -o "$T/a" "$SITE/download/v$V/Irbis-$V.dmg"; curl -sfL -o "$T/b" $SITE/latest/download/Irbis.dmg; curl -sfL -o "$T/c" $SITE/latest/download/Nokto.dmg; for f in a b c; do [ "$(sha "$T/$f")" = "$(sha "$D")" ] || die "the public file is not the one made here"; done; cmp "$T/appcast.xml" "$OUT/appcast.xml" || die "the public list is not the one made here"; echo "Irbis $V is out, and what the public gets is what was made here."
  # Homebrew has a list of its own: the same file, by its version and hash.
  git clone -q --depth 1 "https://github.com/$TAP.git" "$T/tap"; C="$T/tap/Casks/irbis.rb"
  # The first release under the new name. Homebrew reads cask_renames.json and moves everyone who installed "nokto".
  if [ ! -f "$C" ]; then git -C "$T/tap" mv Casks/nokto.rb Casks/irbis.rb; sed -i '' -e 's/cask "nokto"/cask "irbis"/' -e 's/Nokto/Irbis/g' -e 's#nokto-app/nokto#nokto-app/irbis#' "$C"; sed -i '' -e 's/Nokto/Irbis/g' -e 's#nokto-app/nokto#nokto-app/irbis#g' -e 's#tap/nokto#tap/irbis#' -e 's/--cask nokto`/--cask irbis`/' "$T/tap/README.md"; echo '{ "nokto": "irbis" }' > "$T/tap/cask_renames.json"; git -C "$T/tap" add -A; fi
  sed -i '' -e "s/^  version \".*\"/  version \"$V\"/" -e "s/^  sha256 \".*\"/  sha256 \"$(sha "$D")\"/" "$C"; grep -q "version \"$V\"" "$C" && grep -q "$(sha "$D")" "$C" || die "Homebrew still has the old version"
  if ! git -C "$T/tap" diff --quiet HEAD; then git -C "$T/tap" -c user.name="$(git log -1 --format=%an)" -c user.email="$(git log -1 --format=%ae)" commit -qam "Irbis $V"; git -C "$T/tap" push -q; fi; echo "Homebrew has it too." ;;
*) die "usage: ./release.sh prepare|publish VERSION [notes.md]" ;;
esac
