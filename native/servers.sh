#!/bin/bash
# ./servers.sh ZIG   builds the helper for Linux servers into Resources/servers. Only needed after a change in Sources/Keep. ZIG is the program from ziglang.org: Xcode has no linker for Linux.
set -euo pipefail; Z=$(cd "$(dirname "${1:?the path of zig}")" && pwd)/$(basename "$1"); cd "$(dirname "$0")"; O=Resources/servers; mkdir -p $O
for a in x86_64 aarch64; do "$Z" cc -target $a-linux-musl -static -Os -s -Wall -Wextra -Werror -Wno-misleading-indentation -o $O/keep-$a Sources/Keep/main.c Sources/Keep/serve.c; done
cat Sources/Keep/main.c Sources/Keep/serve.c Sources/Keep/far.h Sources/Keep/marks.h | shasum -a 256 | cut -d' ' -f1 > $O/source.sha256; ls -l $O
