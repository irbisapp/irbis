#!/bin/bash
# ./where.sh 0.6.0 < report.txt   writes the functions and lines into a crash report. It needs what release.sh kept of that version on this Mac.
set -euo pipefail; cd "$(dirname "$0")"; D=${1:-}; [ -d "$D" ] || D=.build/release-out/Irbis-$D.dSYM; [ -d "$D" ] || { echo "usage: ./where.sh VERSION < report" >&2; exit 1; }; X=$(echo "$D"/Contents/Resources/DWARF/*)
while IFS= read -r l; do
  if [[ $l =~ ^\ *Irbis\ \+([0-9]+)$ ]]; then echo "  Irbis  $(xcrun atos -o "$X" -arch arm64 -offset "$(printf '0x%x' "${BASH_REMATCH[1]}")")"; else echo "$l"; fi
done
