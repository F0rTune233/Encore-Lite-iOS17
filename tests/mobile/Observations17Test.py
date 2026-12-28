#!/usr/bin/env python3
"""Compile the Observation.Observations backport and check the names Antigravity imports.

Needs a Mac with Xcode (the same xcrun/swiftc the build uses). Run from anywhere:

    python3 tests/mobile/Observations17Test.py

The check is intentionally strict about the six concrete symbols that Antigravity 1.1 imports.
It also asserts that the Swift 6 AsyncSequence/AsyncIteratorProtocol conformance descriptors are
not emitted: iOS 17.0 has the Swift 5.9 protocol layouts, which are not ABI-compatible with a
Swift 6 witness table. See tweak/ios17/compat/Observations17.swift for the reasoning.

When an iOS 17.0 symbol list is available (ENCORE_IOS17_INDEX, local/audit/ios17.0.idx,
ENCORE_IOS17_HAVE, or build/ios17/ref/17.0/have.txt), every undefined symbol of the compiled
object is also checked against it. The output of the build's TaskEntries.c fallback and the built
compatibility library are accepted as the only non-iOS-17 providers.
"""
import os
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


def undefined_symbols(path):
    # nm -u prints one undefined name per line; the name is the last field.
    return {line.split()[-1] for line in run("nm", "-u", str(path)).splitlines() if line.strip()}


# TaskEntries.c supplies these when the compiler (Xcode 26's Swift 6.3.3) emits calls newer than
# iOS 17.0's libswift_Concurrency. They are also verified in the final compatibility library.
ENCORE_PROVIDED = {
    "_swift_task_immediate",
    "_swift_task_isCancelledWithFlags",
    "_swift_task_cancellationShieldPush",
    "_swift_task_cancellationShieldPop",
    "_swift_task_hasActiveCancellationShield",
    "_swift_task_addPriorityEscalationHandler",
    "_swift_task_removePriorityEscalationHandler",
    "_swift_task_getCurrentTaskName",
    "_swift_task_getTaskName",
}

# Emitted by the compiler for availability checks; libSystem has it since iOS 13.5 and later, though
# the reference TBDs the offline index is built from omit private C entry points.
SYSTEM_PROVIDED = {
    "___isPlatformVersionAtLeast",
}


def load_ios17_checker():
    """Return (description, predicate) for the iOS 17.0 symbol set, or (None, None).

    CI can supply the same index used by the audit, or run this after the workflow has generated
    build/ios17/ref/17.0/have.txt. Outside those environments the import check is reported as
    skipped rather than silently pretending to pass.
    """
    here = ROOT / "build/ios17/ref/17.0"
    index = Path(os.environ.get("ENCORE_IOS17_INDEX", ROOT / "local/audit/ios17.0.idx"))
    have = Path(os.environ.get("ENCORE_IOS17_HAVE", here / "have.txt"))
    if have.is_file():
        names = {line.strip() for line in have.read_text().splitlines() if line.strip()}
        return "have.txt (%d symbols)" % len(names), lambda n: n in names
    if index.is_file():
        import hashlib
        data = index.read_bytes()

        def in_index(name):
            target = hashlib.sha256(name.encode()).digest()[:12]
            lo, hi = 0, len(data) // 12
            while lo < hi:
                mid = (lo + hi) // 2
                record = data[12 * mid:12 * mid + 12]
                if record == target:
                    return True
                if record < target:
                    lo = mid + 1
                else:
                    hi = mid
            return False

        return "ios17.0.idx (%d symbols)" % (len(data) // 12), in_index
    return None, None


def encore_exports():
    """Symbols exported by the built compatibility library, when one is available."""
    candidates = [
        os.environ.get("ENCORE_COMPAT_LIB"),
        ROOT / "build/ios17/ref/17.0/compat/EncoreApps17.dylib",
        ROOT / "local/audit/lib-25.dylib",
    ]
    for candidate in candidates:
        if candidate and Path(candidate).is_file():
            return symbols(Path(candidate)), Path(candidate)
    return set(), None


def main():
    sdk = run("xcrun", "--sdk", "iphoneos", "--show-sdk-path").strip()
    if not sdk:
        raise SystemExit("no iPhoneOS SDK")
    with tempfile.TemporaryDirectory(prefix="encore-observations-") as tmp:
        tmp = Path(tmp)
        swift = [
            "xcrun", "--sdk", "iphoneos", "swiftc", "-target", TARGET, "-sdk", sdk,
            "-parse-as-library", "-enable-library-evolution", "-O", "-wmo", "-suppress-warnings",
            "-Xfrontend", "-disable-availability-checking",
            "-Xfrontend", "-disable-autolink-frameworks",
            "-Xfrontend", "-disable-cross-import-overlays",
        ]
        obj = tmp / "Observations17.o"
        run(*swift, "-module-name", "EncoreObservations", "-Xfrontend", "-module-abi-name",
            "-Xfrontend", "Observation", "-emit-object", COMPAT / "Observations17.swift", "-o", obj)
        got = symbols(obj)

        required = {
            # Antigravity's six unmatched strong imports after ios26.25.
            "_$s11Observation12ObservationsVMn",
            "_$s11Observation12ObservationsV17makeAsyncIteratorAC0E0Vyxq__GyF",
            "_$s11Observation12ObservationsV8IteratorV4next9isolationxSgScA_pSgYi_tYaq_YKF",
            "_$s11Observation12ObservationsV8IteratorV4next9isolationxSgScA_pSgYi_tYaq_YKFTu",
            "_$s11Observation12ObservationsV8IteratorVMn",
            "_$s11Observation12ObservationsVyACyxq_GxyYbq_YKYAccfC",
        }
        missing = sorted(required - got)
        if missing:
            sys.stderr.write("Observations17.swift: missing exports:\n  %s\n" % "\n  ".join(missing))
            sys.exit(1)

        # Deliberately omitted; see the source header. If either appears, the ABI mismatch with
        # iOS 17's Swift 5.9 protocols would be back.
        forbidden = {
            "_$s11Observation12ObservationsVyxq_GSciAAMc",
            "_$s11Observation12ObservationsV8IteratorVyxq__GScIAAMc",
        }
        unexpected = sorted(forbidden & got)
        if unexpected:
            sys.stderr.write(
                "Observations17.swift: conformance descriptors unexpectedly emitted:\n  %s\n"
                % "\n  ".join(unexpected))
            sys.exit(1)

        print("Observations17.swift: %d required symbols OK; no AsyncSequence conformance emitted"
              % len(required))

        undefined = undefined_symbols(obj)
        # The only Observation symbol this source may import is the Swift 5.9 tracking function,
        # which is present on iOS 17.0. Any other Observation reference means a newer API slipped
        # into the compiled body and would be a weak import on iOS 17.
        allowed_observation = {"_$s11Observation04withA8Tracking_8onChangexxyXE_yyYbcyXKtlF"}
        extra_observation = sorted(
            s for s in undefined
            if s.startswith("_$s11Observation") and s not in allowed_observation
        )
        if extra_observation:
            sys.stderr.write(
                "Observations17.swift: unexpected Observation imports (newer than iOS 17.0):\n  %s\n"
                % "\n  ".join(extra_observation))
            sys.exit(1)

        description, in_ios17 = load_ios17_checker()
        if in_ios17 is None:
            print("Observations17.swift: import check skipped (no iOS 17.0 index/have.txt)")
            return
        provided, lib = encore_exports()
        missing = sorted(
            s for s in undefined
            if s not in ENCORE_PROVIDED
            and s not in SYSTEM_PROVIDED
            and s not in provided
            and not s.startswith("__swift_FORCE_LOAD_$_")
            and not in_ios17(s)
        )
        if missing:
            sys.stderr.write(
                "Observations17.swift: undefined symbols absent from iOS 17.0 and Encore:\n  %s\n"
                % "\n  ".join(missing))
            sys.exit(1)
        print("Observations17.swift: %d imports all present on iOS 17.0%s (checked against %s)"
              % (len(undefined), " or provided by Encore" if provided else "", description))


if __name__ == "__main__":
    main()
