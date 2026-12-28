#!/bin/sh
# Builds the app, the test build and the tests, then runs every test in its own process, four at a time, each with a time limit.
# Usage: ./test.sh [name filter]. ./test.sh --built [name filter] uses the last build, so separate groups can run side by side. A test that crashes is printed as CRASH, never hidden.
if [ "$1" = --one ]; then
  n=$(basename "$2"); perl -e 'alarm 50; exec @ARGV' "$X" -XCTest "NoktoTests.$2" "$B" > "$L/$n.log" 2>&1; c=$?
  if [ "$c" = 0 ] && grep -q "Executed 1 test" "$L/$n.log"; then if grep -q " skipped (" "$L/$n.log"; then echo "SKIP $2"; else echo "pass $2"; fi; exit 0; fi
  # Swift stops a program with signal 5 when it would read past the end of a list or unwrap nothing. The shell calls that "Trace/BPT trap".
  case $c in 142) w="TIMEOUT";; 133) w="CRASH (signal 5, Trace/BPT trap: Swift stopped it)";; 129|13?|14?|15?) w="CRASH (signal $((c - 128)))";; *) w="FAIL ($c)";; esac
  echo "$w $2"; grep -A4 'error:\|Fatal error' "$L/$n.log" | grep -v '^Test\|Executed' | cut -c1-900; exit 0
fi
built=; [ "$1" = --built ] && { built=1; shift; }
cd "$(dirname "$0")"; mkdir -p build; [ -d /Applications/Xcode.app ] && export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
F="--scratch-path .build/driver -Xswiftc -DNOKTO_DRIVER"
if [ -z "$built" ]; then
./build.sh > build/app.log 2>&1 & a=$!
./build.sh driver > build/driver.log 2>&1 && swift build --build-tests $F > build/tests-build.log 2>&1; d=$?
wait $a && [ $d = 0 ] || { grep -h error: build/app.log build/driver.log build/tests-build.log; echo "The build failed"; exit 1; }
fi
export B="$(swift build $F --show-bin-path)/NoktoTests.xctest" X="$(xcrun -f xctest)" L="$(mktemp -d)"
for f in Tests/NoktoTests/*Tests.swift; do n=$(grep -oE '(class|extension) [A-Za-z]+Tests' $f | head -1 | cut -d' ' -f2); grep -oE 'func test[A-Za-z]+' $f | sed "s/func /$n\//"; done | grep -E "${1:-.}" > "$L/list"
xargs -P "${JOBS:-4}" -n 1 ./test.sh --one < "$L/list" | tee "$L/all"
want=$(wc -l < "$L/list" | tr -d ' '); got=$(grep -c ^pass "$L/all"); echo "$got passed of $want"; [ "$got" = "$want" ]
