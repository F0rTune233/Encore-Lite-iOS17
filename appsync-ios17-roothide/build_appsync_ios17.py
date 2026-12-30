#!/usr/bin/env python3
"""Build AppSync Unified for iOS 17.0 Dopamine-RootHide (iphoneos-arm64e).

Produces a clean, RootHide-native Sileo .deb package:
  build/appsync-ios17/ai.akemi.appsyncunified_118.0-ios17-roothide1_iphoneos-arm64e.deb
"""
import hashlib
import io
import lzma
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tarfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
OUT = ROOT / 'build/appsync-ios17'

os.environ.setdefault('ENCORE_IOS_MIN', '17.0')
sys.path.insert(0, str(ROOT / 'scripts'))
from apple_platform import target_platform  # noqa: E402

TIME = 1797984000
TWEAKS = 'Library/MobileSubstrate/DynamicLibraries/'
VERSION = '118.0-ios17-roothide1'

CONTROL = f"""Package: ai.akemi.appsyncunified
Name: AppSync Unified (iOS 17 RootHide)
Version: {VERSION}
Architecture: iphoneos-arm64e
Section: Tweaks
Maintainer: Karen/akemi (iOS 17 RootHide port)
Author: Karen/akemi, Linus Yang
Depends: firmware (>= 17.0), firmware (<< 18.0), ellekit
Provides: appsync, net.angelxwind.appsyncunified
Conflicts: us.hackulo.appsync50, us.hackulo.appsync50plus, net.angelxwind.appsyncunified, xyz.cypwn.appsyncunified, com.dao.appsyncunified
Replaces: us.hackulo.appsync50, net.angelxwind.appsyncunified
Description: Enables the ability to install and run unsigned/fakesigned iOS applications on iOS 17.0 (Dopamine-RootHide).
 Native RootHide (iphoneos-arm64e) build of AppSync Unified (GPL-3.0) with dynamic ElleKit
 hooking for installd and FrontBoardServices. Create /private/var/tmp/appsync.off to disable.
"""

POSTINST = """#!/bin/sh
set -e
[ "$1" = configure ] || [ "$1" = triggered ] || exit 0
killall -9 installd 2>/dev/null || true
if [ -n "$CYDIA" ]; then
    set -- $CYDIA
    [ "$2" = 1 ] && echo finish:restart >&"$1"
fi
exit 0
"""

POSTRM = """#!/bin/sh
set -e
killall -9 installd 2>/dev/null || true
if [ -n "$CYDIA" ]; then
    set -- $CYDIA
    [ "$2" = 1 ] && echo finish:restart >&"$1"
fi
exit 0
"""


def run(*args):
    subprocess.run([str(a) for a in args], check=True)


def build_fat_dylib(name, sources, extra_flags):
    sdk = subprocess.check_output(['xcrun', '--show-sdk-path'], text=True).strip()
    out = OUT / 'device' / name
    out.parent.mkdir(parents=True, exist_ok=True)
    parts = []
    for arch in ('arm64', 'arm64e'):
        part = out.with_name(f'{name}.{arch}')
        objs = []
        for src in sources:
            obj = out.with_name(f'{name}.{src.stem}.{arch}.o')
            is_cxx = src.suffix in ('.cpp', '.mm')
            compiler = 'clang++' if is_cxx else 'clang'
            lang_flags = ['-std=c++17'] if is_cxx else []
            run(
                'xcrun', compiler, '-target', f'{arch}-apple-ios17.0-macabi',
                '-isysroot', sdk, '-mcpu=apple-a12', '-O2', '-DNDEBUG', '-Wall',
                '-Wno-deprecated-declarations', '-Wno-unused-function',
                f'-ffile-prefix-map={ROOT}=encore',
                *lang_flags, *extra_flags, '-c', src, '-o', obj,
            )
            objs.append(obj)
        linker = 'clang++' if any(s.suffix in ('.cpp', '.mm') for s in sources) else 'clang'
        run(
            'xcrun', linker, '-target', f'{arch}-apple-ios17.0-macabi',
            '-isysroot', sdk, '-mcpu=apple-a12', '-dynamiclib',
            '-install_name', f'/{TWEAKS}{name}',
            *objs, '-framework', 'Foundation', '-framework', 'Security', '-framework', 'CoreFoundation',
            '-o', part,
        )
        for obj in objs:
            obj.unlink()
        target_platform(part, device=True, preserve_minimum=True)
        run('strip', '-x', part)
        parts.append(part)
    run('lipo', '-create', *parts, '-output', out)
    for part in parts:
        part.unlink()
    run('ldid', '-S', out)
    return out


def archive(files):
    raw = io.BytesIO()
    with tarfile.open(fileobj=raw, mode='w', format=tarfile.GNU_FORMAT) as tar:
        def add(name, data=None, mode=0o755):
            entry = tarfile.TarInfo('./' + name if name else './')
            entry.mtime, entry.uname, entry.gname, entry.mode = TIME, 'root', 'wheel', mode
            entry.type = tarfile.DIRTYPE if data is None else tarfile.REGTYPE
            entry.size = len(data or b'')
            tar.addfile(entry, io.BytesIO(data) if data is not None else None)

        for folder in sorted({'/'.join(n.split('/')[:i]) for n in files for i in range(n.count('/') + 1)}):
            add(folder)
        for name, (data, mode) in sorted(files.items()):
            add(name, data, mode)
    return lzma.compress(raw.getvalue(), preset=9)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    # Verify iOS 17.0 libmis.dylib symbol if TBDs are available
    tbds = Path(os.environ.get('ENCORE_IOS_TBDS', str(ROOT / 'build/ios17_tbds')))
    libmis_tbd = tbds / 'libmis.dylib.tbd'
    if libmis_tbd.is_file():
        txt = libmis_tbd.read_text()
        has_prog = 'MISValidateSignatureAndCopyInfoWithProgress' in txt
        has_plain = 'MISValidateSignatureAndCopyInfo' in txt
        print(f'iOS 17.0 libmis.dylib.tbd check: WithProgress={has_prog}, Plain={has_plain}')
        if not (has_prog or has_plain):
            raise SystemExit('ERROR: Neither MISValidateSignatureAndCopyInfo* found in iOS 17.0 libmis.dylib.tbd!')

    installd_dylib = build_fat_dylib(
        'AppSyncUnified-installd.dylib',
        [HERE / 'AppSyncUnified-installd.m', HERE / 'cdhash.m', HERE / 'dump.cpp'],
        ['-fno-objc-arc', '-I', str(HERE)],
    )
    frontboard_dylib = build_fat_dylib(
        'AppSyncUnified-FrontBoard.dylib',
        [HERE / 'AppSyncUnified-FrontBoard.m'],
        ['-fobjc-arc'],
    )

    files = {
        TWEAKS + 'AppSyncUnified-installd.dylib': (installd_dylib.read_bytes(), 0o755),
        TWEAKS + 'AppSyncUnified-installd.plist': ((HERE / 'AppSyncUnified-installd.plist').read_bytes(), 0o644),
        TWEAKS + 'AppSyncUnified-FrontBoard.dylib': (frontboard_dylib.read_bytes(), 0o755),
        TWEAKS + 'AppSyncUnified-FrontBoard.plist': ((HERE / 'AppSyncUnified-FrontBoard.plist').read_bytes(), 0o644),
        'usr/share/doc/ai.akemi.appsyncunified/LICENSE': ((HERE / 'LICENSE').read_bytes(), 0o644),
    }
    for name, (data, _) in files.items():
        assert b'/Users/' not in data, 'local path leaked in ' + name

    size = max(1, sum(len(d) for d, _ in files.values()) // 1024)
    meta = {
        'control': ((CONTROL.rstrip('\n') + f'\nInstalled-Size: {size}\n').encode('utf-8'), 0o644),
        'md5sums': (''.join(f'{hashlib.md5(d).hexdigest()}  {n}\n' for n, (d, _) in sorted(files.items())).encode('utf-8'), 0o644),
        'postinst': (POSTINST.encode('utf-8'), 0o755),
        'postrm': (POSTRM.encode('utf-8'), 0o755),
    }

    deb_out = OUT / f'ai.akemi.appsyncunified_{VERSION}_iphoneos-arm64e.deb'
    deb = b'!<arch>\n'
    for name, data in (('debian-binary', b'2.0\n'), ('control.tar.xz', archive(meta)), ('data.tar.xz', archive(files))):
        deb += ('%-16s%-12d%-6d%-6d%-8s%-10d`\n' % (name, TIME, 0, 0, '100644', len(data))).encode('ascii') + data + b'\n' * (len(data) % 2)
    deb_out.write_bytes(deb)
    print(f'{deb_out}: {len(files)} files, {deb_out.stat().st_size:,} bytes, sha256={hashlib.sha256(deb).hexdigest()}')


if __name__ == '__main__':
    main()
