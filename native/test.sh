#!/bin/sh
# Builds once, then runs every test in its own process, four at a time, each with a time limit. Usage: ./test.sh [name filter]
if [ "$1" = --one ]; then
  n=$(basename "$2"); perl -e 'alarm 50; exec @ARGV' "$X" -XCTest "CueTests.$2" "$B" > "$L/$n.log" 2>&1; c=$?
  grep -q "Executed 1 test" "$L/$n.log" || c="did not finish, $c"
  if [ "$c" = 0 ]; then echo "pass $2"; else echo "FAIL ($c) $2"; grep -A2 'error:' "$L/$n.log" | grep -v '^Test\|Executed' | cut -c1-700; fi; exit 0
fi
cd "$(dirname "$0")"; mkdir -p build; [ -d /Applications/Xcode.app ] && export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
swift build --build-tests >build/tests-build.log 2>&1 || { grep error: build/tests-build.log; exit 1; }
export B="$(swift build --show-bin-path)/CueTests.xctest" X="$(xcrun -f xctest)" L="$(mktemp -d)"
for f in Tests/CueTests/*Tests.swift; do n=$(basename $f .swift); grep -oE 'func test[A-Za-z]+' $f | sed "s/func /$n\//"; done | grep "${1:-.}" > "$L/list"
xargs -P 4 -n 1 ./test.sh --one < "$L/list" | tee "$L/all"
want=$(wc -l < "$L/list" | tr -d ' '); got=$(grep -c ^pass "$L/all"); echo "$got passed of $want"; [ "$got" = "$want" ]
