#!/usr/bin/env python3
"""Compile the iOS 26 framework backports and check the names the patched apps import.

Needs a Mac with Xcode (the same xcrun/clang/swiftc the build uses). Run from anywhere:

    python3 tests/mobile/FrameworkBackports26.py

This catches the two failures the full build would not: a source that does not compile, and a
Swift declaration whose mangled name differs from the one an app imports (the link would succeed
with the wrong name, and the app would still see a weak import).
"""
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
COMPAT = ROOT / "tweak/ios17/compat"
TARGET = "arm64-apple-ios17.0"


def run(*args):
    result = subprocess.run([str(a) for a in args], capture_output=True, text=True)
    if result.returncode:
        sys.stderr.write(result.stdout)
        sys.stderr.write(result.stderr)
        raise SystemExit("failed: %s" % " ".join(str(a) for a in args[:6]))
    return result.stdout


def symbols(path):
    return {line.strip() for line in run("nm", "-gjU", path).splitlines() if line.strip()}


def expect(name, got, wanted):
    missing = sorted(set(wanted) - got)
    if missing:
        sys.stderr.write("%s: missing exports:\n  %s\n" % (name, "\n  ".join(missing)))
        sys.exit(1)
    print("%s: %d expected symbols OK" % (name, len(wanted)))


def main():
    sdk = run("xcrun", "--sdk", "iphoneos", "--show-sdk-path").strip()
    if not sdk:
        raise SystemExit("no iPhoneOS SDK")
    with tempfile.TemporaryDirectory(prefix="encore-frameworks-") as tmp:
        tmp = Path(tmp)
        clang = ["xcrun", "clang", "-target", TARGET, "-isysroot", sdk, "-O2", "-w", "-fobjc-arc", "-c"]

        metrics = tmp / "FrameworkSymbols26.o"
        run(*clang, COMPAT / "FrameworkSymbols26.m", "-o", metrics)
        expect("FrameworkSymbols26.m", symbols(metrics),
               {"_WKWebsiteDataTypeScreenTime", "_os_security_config_get"})

        background = tmp / "BackgroundContinued26.o"
        run(*clang, COMPAT / "BackgroundContinued26.m", "-o", background)
        expect("BackgroundContinued26.m", symbols(background), {
            "_OBJC_CLASS_$_BGContinuedProcessingTask",
            "_OBJC_METACLASS_$_BGContinuedProcessingTask",
            "_OBJC_CLASS_$_BGContinuedProcessingTaskRequest",
            "_OBJC_METACLASS_$_BGContinuedProcessingTaskRequest",
        })

        swift = ["xcrun", "--sdk", "iphoneos", "swiftc", "-target", TARGET, "-sdk", sdk,
                 "-parse-as-library", "-enable-library-evolution", "-O", "-wmo", "-suppress-warnings",
                 "-Xfrontend", "-disable-availability-checking", "-Xfrontend", "-disable-autolink-frameworks",
                 "-Xfrontend", "-disable-cross-import-overlays"]

        storekit = tmp / "StoreKitInvalidRequest17.o"
        run(*swift, "-module-name", "EncoreInvalidRequest17", "-Xfrontend", "-module-abi-name",
            "-Xfrontend", "StoreKit", "-emit-object", COMPAT / "StoreKitInvalidRequest17.swift", "-o", storekit)
        # swift-demangle: ...V4codes5Int64Vvg is "StoreKit.InvalidRequestError.code.getter : Swift.Int64"
        # (4code + s5Int64V); message is ...V7messageSSvg. The property is `code`, not `codes`.
        expect("StoreKitInvalidRequest17.swift", symbols(storekit), {
            "_$s8StoreKit19InvalidRequestErrorVMn",
            "_$s8StoreKit19InvalidRequestErrorV4codes5Int64Vvg",
            "_$s8StoreKit19InvalidRequestErrorV7messageSSvg",
        })

        bundle = tmp / "BundleDsoHandle17.o"
        run(*swift, "-module-name", "EncoreBundleDsoHandle17", "-Xfrontend", "-module-abi-name",
            "-Xfrontend", "Foundation", "-emit-object", COMPAT / "BundleDsoHandle17.swift", "-o", bundle)
        # The iOS 26 Foundation exports this internal initializer; the public init(_dsoHandle:)
        # calls it when the app's minimum OS makes the availability check constant true.
        expect("BundleDsoHandle17.swift", symbols(bundle), {
            "_$sSo8NSBundleC10FoundationE11__dsoHandleABSgSV_tcfC",
        })


if __name__ == "__main__":
    main()
