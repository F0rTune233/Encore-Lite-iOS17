#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
sdk="${1:?provide the directory containing the iOS text-based stubs}"
ios_min="${ENCORE_IOS_MIN:-16.0}"
src=shims/swift-signal
out=build/swift-signal
mkdir -p "$out"
library="$out/libswift_signal.dylib"
clang -target "arm64-apple-ios${ios_min}" -O2 -Wall -Werror -Wno-incompatible-sysroot -nostdinc -c "$src/Signal.c" -o "$out/Signal.o"
xcrun ld -dylib -arch arm64 -platform_version ios "$ios_min" "$ios_min" \
    -install_name /usr/lib/swift/libswift_signal.dylib -current_version 1.0 -compatibility_version 1.0 \
    -reexported_symbols_list "$src/reexports.txt" "$out/Signal.o" \
    "$sdk/libswiftDarwin.dylib.tbd" "$sdk/libSystem.B.dylib.tbd" -o "$library"
codesign -f -s - "$library"
codesign --verify --strict "$library"
otool -L "$library"
dyld_info -exports "$library" > "$out/exports.txt"
diff -u "$src/reexports.txt" <(awk '/\[re-export\]/ && /from libswiftDarwin/ {print $2}' "$out/exports.txt")
grep -Fq '__swift_FORCE_LOAD_$_swift_signal' "$out/exports.txt"
shasum -a 256 "$library"
