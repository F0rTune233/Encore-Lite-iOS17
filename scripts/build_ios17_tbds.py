#!/usr/bin/env python3
"""Generate text-based export stubs (.tbd) and _cache_images.txt from an iOS 17.0 dyld_shared_cache.

  build_ios17_tbds.py --cache PATH [--out build/ios17_tbds]

Writes stubs for system libraries (/usr/lib/*.dylib, /usr/lib/swift/*.dylib) and public/private
frameworks so all iOS 17.0 compatibility libraries and SDK catalogs build cleanly with zero
unpublished local files.
"""
import argparse
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / 'scripts/modern/relink27'))
import dsc  # noqa: E402

DEFAULT_CACHE = ROOT / 'build/ios17-cache/dyld_shared_cache_arm64e'
DEFAULT_OUT = ROOT / 'build/ios17_tbds'


def exports(cache, path, seen=None):
    """All symbols exported by `path`, including re-exported libraries."""
    seen = seen if seen is not None else set()
    if path in seen or path not in cache.by_path:
        return set()
    seen.add(path)
    image = cache.by_path[path].parse()
    names = set(image.exports())
    for kind, dep in ((d[0], d[1]) for d in image.deps):
        if kind == 'reexport':
            names |= exports(cache, dep, seen)
    return names


def wanted(path):
    if path.startswith('/usr/lib/swift/') and path.endswith('.dylib'):
        return True
    if path.startswith('/usr/lib/') and path.count('/') == 3 and path.endswith('.dylib'):
        return True
    parts = path.split('/')
    return (path.startswith(('/System/Library/Frameworks/', '/System/Library/PrivateFrameworks/'))
            and len(parts) >= 3 and parts[-2] == parts[-1] + '.framework')


def quote_yaml(sym):
    return "'" + sym.replace("'", "''") + "'"


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--cache', type=Path, default=DEFAULT_CACHE)
    ap.add_argument('--out', type=Path, default=DEFAULT_OUT)
    args = ap.parse_args()

    cache = dsc.Cache(str(args.cache))
    args.out.mkdir(parents=True, exist_ok=True)
    (args.out / '_cache_images.txt').write_text('\n'.join(sorted(cache.by_path)) + '\n')

    written = 0
    for path in sorted(cache.by_path):
        if not wanted(path):
            continue
        target = args.out / (path.rsplit('/', 1)[-1] + '.tbd')
        names = sorted(exports(cache, path))
        if not names:
            continue
        # Separate ObjC classes/metaclasses if needed? tapi-tbd v4 accepts raw symbol names
        # (including _OBJC_CLASS_$_* and _OBJC_METACLASS_$_*) directly in `symbols:`.
        target.write_text(
            "--- !tapi-tbd\n"
            "tbd-version: 4\n"
            "targets: [ arm64-ios ]\n"
            f"install-name: '{path}'\n"
            "exports:\n"
            "  - targets: [ arm64-ios ]\n"
            f"    symbols: [ {', '.join(quote_yaml(n) for n in names)} ]\n"
            "...\n"
        )
        written += 1

    print(f'wrote {written} stubs and _cache_images.txt ({len(cache.by_path)} images) into {args.out}')


if __name__ == '__main__':
    main()
