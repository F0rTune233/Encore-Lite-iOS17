#!/usr/bin/env bash
# Exercise provider selection with a synthetic iOS 17 client and two mock libraries.
# On Linux this needs clang and ld64.lld. No SDK or application files are used.
set -eu
root="$(cd "$(dirname "$0")/../.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cd "$work"
if [ "$(uname)" = Darwin ]; then
    linker=ld
else
    linker=ld64.lld
fi
src="$root/tweak/patcher"
${CXX:-c++} -std=c++17 -DENCORE_SYSTEM=17 -DENCORE_IOS26 -I"$src" \
    "$root/tests/mobile/NativeProviders17.cpp" "$src/rewrite.cpp" "$src/fixups.cpp" -o test
target=arm64-apple-ios17.0
fixture() {
    clang -target "$target" -x c -c - -o "$1.o"
    "$linker" -dylib -arch arm64 -platform_version ios 17 17 -install_name "$2" "$1.o" -o "$1.dylib"
}
echo "int registrar, weakNative, laterObservation;" | fixture observation /usr/lib/swift/libswiftObservation.dylib
echo "int nativeSymbol, newSymbol, weakLater;" | fixture symbols /System/Library/Frameworks/Symbols.framework/Symbols
printf 'int nativeMapSymbol;\nint cl_location __asm__("_OBJC_CLASS_$_CLLocation");\n' | fixture mapkit /System/Library/Frameworks/MapKit.framework/MapKit
clang -target "$target" -x c -c - -o use.o <<'C'
extern int registrar, laterObservation, nativeSymbol, newSymbol, nativeMapSymbol;
extern int cl_location __asm__("_OBJC_CLASS_$_CLLocation");
extern int weakNative __attribute__((weak_import)), weakLater __attribute__((weak_import));
int *const values[]={&registrar, &weakNative, &laterObservation, &nativeSymbol, &newSymbol, &weakLater, &nativeMapSymbol, &cl_location};
C
"$linker" -dylib -arch arm64 -platform_version ios 17 17 -headerpad 0x500 use.o observation.dylib symbols.dylib mapkit.dylib -o use.dylib
./test use.dylib
