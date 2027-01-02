"""The package for iOS 17.0: build/ios17/dev.px86.encore-lite17_<version>_iphoneos-arm64.deb

  package.py --roothide   the same for RootHide: ..._iphoneos-arm64e.deb. As in ../build.py, its files have no /var/jb before them, and
                          its tools take the phone's own files as /rootfs/...
  package.py [17.0 ...]   (only some systems: a package to test, with a version below the real one) after build_compat.py for each of SYSTEMS, which makes the libraries that go into the apps (needs numpy, for ../build.py)

The install hook, the patcher with its decryption helpers and libraries, the control app, and a launch daemon. The iOS 26 extended build
runs `encore-patch auto`, so App Store installs and updates are adapted like the package for iOS 18; the regular iOS 17 build runs
`encore-patch requests`, which only does what the control app asks for. No hook in SpringBoard.

The v5 (iOS 26/27) decryptor is the wrapper cross-compiled for the phone with Go and cgo
(decrypt_v5), plus the prebuilt hermes binary bundled beside it as
usr/libexec/encore-lite/hermes. hermes is copied verbatim, with upstream's own signature,
after its SHA-256 is checked against HERMES_SHA256 below."""
import hashlib
import os
import plistlib
import re
import shutil
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
sys.path.insert(0, str(HERE.parent))
from build import TIME, archive  # noqa: E402

OUT = ROOT / 'build/ios17'
WORK = OUT / 'package'
SDK = subprocess.check_output(['xcrun', '--sdk', 'iphoneos', '--show-sdk-path'], text=True).strip()
ROOTHIDE = '--roothide' in sys.argv
RELEASE = '--release' in sys.argv
IOS26 = '--ios26' in sys.argv
IOS26_REVISION = 69
HERMES = ROOT / 'third_party/hermes/hermes-arm64-3'
HERMES_SHA256 = 'a06ec2cd4f461cfaca462542a2c9094f7c62883a4a3960b97b351de233727d82'
BASE_VERSION = re.search(r'^Version: ([0-9.]+)-ios', (HERE / 'package/control').read_text(), re.M)[1]
IOS = ['-target', 'arm64-apple-ios17.0', '-isysroot', SDK, '-O2', '-DENCORE_SYSTEM=17', *(['-DENCORE_IOS26'] if IOS26 else [])]
CHOSEN = tuple(a for a in sys.argv[1:] if a not in ('--roothide', '--release', '--ios26'))
SYSTEMS = CHOSEN or ('17.0',)
JB = '' if ROOTHIDE else 'var/jb/'
PREFIX = '' if ROOTHIDE else '/var/jb'
SYSTEM = '/rootfs' if ROOTHIDE else ''              # before one of iOS's own files, for the jailbreak's tools
ARCHITECTURE = 'iphoneos-arm64e' if ROOTHIDE else 'iphoneos-arm64'
TWEAKS = 'Library/MobileSubstrate/DynamicLibraries/'
NOT_NEEDED = ('com.apple.private.mobileinstall.allowedSPI',)        # of the control app: it installs nothing here


def run(*command, **options):
    done = subprocess.run([str(c) for c in command], capture_output=True, text=True, **options)
    if done.returncode: sys.exit('%s\n%s' % (' '.join(map(str, command))[:200], done.stderr[-3000:]))


def patcher():
    def compile_(source):
        o = WORK / (source.stem + '.o')
        run('clang++', *IOS, '-std=c++17', '-DENCORE_JAILBREAK=%d' % (2 if ROOTHIDE else 1), '-w', *(['-fobjc-arc'] if source.suffix == '.mm' else []), '-c', source, '-o', o)
        return o
    with ThreadPoolExecutor() as pool:
        objects = list(pool.map(compile_, [ROOT / 'tweak/patcher' / n for n in ('metallib.cpp', 'fixups.cpp', 'rewrite.cpp', 'exports.cpp', 'ipa.cpp', 'fairplay_offline.mm', 'main.mm')]))
    out = WORK / 'encore-patch'
    run('clang++', *IOS, *objects, '-framework', 'Foundation', '-framework', 'Security', '-lsqlite3', '-lz', '-o', out)
    rights = plistlib.loads((ROOT / 'tweak/patcher/entitlements.plist').read_bytes())
    rights['com.apple.CommCenter.fine-grained'] = ['data-allowed-write']         # encore-patch network
    path = WORK / 'patcher-entitlements.plist'; path.write_bytes(plistlib.dumps(rights))
    run('ldid', '-S%s' % path, out)
    return out


def decrypter():
    source = ROOT / 'third_party/ipadecrypt-helper'
    out = WORK / 'decrypt'
    run('clang', *IOS, '-mcpu=apple-a9', '-Wno-deprecated-declarations', '-Wno-unused-function', *sorted(source.glob('*.c')), '-lz', '-o', out)
    run('ldid', '-S%s' % (source / 'entitlements.plist'), out)
    return out


def decrypt_v5():                # the v5 (iOS 26/27) decryptor wrapper: Go + cgo for arm64, for the phone
    source = ROOT / 'tweak/decrypt/encore-decrypt.go'
    out = WORK / 'encore-decrypt'
    env = dict(os.environ, GOOS='ios', GOARCH='arm64', CGO_ENABLED='1',
               CC='clang -arch arm64 -isysroot %s -miphoneos-version-min=17.0' % SDK)
    run('go', 'build', '-trimpath', '-ldflags', '-s -w', '-o', out, source, env=env, cwd=source.parent)
    run('ldid', '-S%s' % (ROOT / 'tweak/decrypt/entitlements.plist'), out)
    return out


def hermes_binary():             # the prebuilt v5 decryptor: upstream's binary, copied verbatim and not re-signed
    if not HERMES.is_file():
        sys.exit('%s: bundled hermes is missing' % HERMES.relative_to(ROOT))
    digest = hashlib.sha256(HERMES.read_bytes()).hexdigest()
    if digest != HERMES_SHA256:
        sys.exit('%s: SHA-256 %s does not match the pinned %s' % (HERMES.relative_to(ROOT), digest, HERMES_SHA256))
    return HERMES


def widget():                   # shims/widget-memory: the memory limit of third-party widget extensions
    out = WORK / 'encore-widget-memory'
    run('clang', *IOS, '-Wall', '-framework', 'CoreFoundation', ROOT / 'shims/widget-memory/encore-widget-memory.c', '-o', out)
    if ROOTHIDE:
        run('ldid', '-S%s' % (ROOT / 'tweak/package/widget-memory.plist'), out)
    else:
        run('ldid', '-S', out)
    return out


def installer():
    out = WORK / 'EncoreInstaller.dylib'
    run('clang', *IOS, '-arch', 'arm64', '-arch', 'arm64e', '-fobjc-arc', '-Wall', '-Werror', '-dynamiclib', '-install_name', '/' + JB + TWEAKS + out.name,
        ROOT / 'tweak/installer/EncoreInstaller.m', '-framework', 'Foundation', '-lsqlite3', '-o', out)
    run('ldid', '-S', out)
    return out


def app():
    source = ROOT / 'tweak/app'
    out = WORK / 'EncoreLite.app'
    shutil.rmtree(out, ignore_errors=True)
    out.mkdir()
    run('clang', *IOS, '-fobjc-arc', '-Wall', source / 'EncoreLite.m', '-lz', '-o', out / 'EncoreLite',
        *(x for f in ('UIKit', 'Foundation', 'CoreGraphics', 'UserNotifications', 'WebKit') for x in ('-framework', f)))
    info = plistlib.loads((source / 'Info.plist').read_bytes())
    info['MinimumOSVersion'] = '17.0'
    info['CFBundleShortVersionString'] = BASE_VERSION
    if IOS26:
        info['CFBundleVersion'] = str(IOS26_REVISION)
    (out / 'Info.plist').write_bytes(plistlib.dumps(info))
    for name in ('AppIcon60x60@2x', 'AppIcon60x60@3x', 'mark@2x', 'mark@3x'): shutil.copy(source / 'icons' / (name + '.png'), out)
    for table in sorted(source.glob('*.lproj/Localizable.strings')):
        (out / table.parent.name).mkdir()
        run('plutil', '-convert', 'binary1', '-o', out / table.parent.name / table.name, table)
    rights = plistlib.loads((source / 'entitlements.plist').read_bytes())
    if not IOS26:
        for name in NOT_NEEDED: rights.pop(name)
    names = 'com.apple.security.exception.mach-lookup.global-name'
    if not IOS26:
        rights[names] = [n for n in rights[names] if n not in ('com.apple.mobile.installd', 'com.apple.lsd.modifydb')]
    # Asking the App Store's daemon for a fresh list of updates.
    rights[names] += ['com.apple.appstored.xpc', 'com.apple.appstored.xpc.updates']
    rights.update({n: True for n in ('com.apple.appstored.private', 'com.apple.appstored.xpc.updates', 'com.apple.itunesstored.private')})
    rights['com.apple.private.appstored'] = ['Update']
    (WORK / 'app.plist').write_bytes(plistlib.dumps(rights))
    run('ldid', '-S%s' % (WORK / 'app.plist'), out / 'EncoreLite')
    return out


def library(path, name):
    out = WORK / name
    out.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy(path, out)
    subprocess.run(['codesign', '--remove-signature', out], capture_output=True)
    run('ldid', '-S', out)
    return out


def main():
    hermes = hermes_binary()
    shutil.rmtree(WORK, ignore_errors=True)
    WORK.mkdir(parents=True)
    with ThreadPoolExecutor() as pool:
        tasks = [pool.submit(f) for f in (patcher, decrypter, decrypt_v5, widget, installer, app)]
        patch, helper, wrapper, widgets, hook, control = (f.result() for f in tasks)
    libraries, texts = {}, {}
    for system in SYSTEMS:
        compat = OUT / 'ref' / system / 'compat'
        for name in ('EncoreApps16.dylib', 'libswift_errno.dylib', 'libswift_stdio.dylib', 'libswift_signal.dylib'):        # the first as the shims look for it
            libraries['usr/lib/encore-lite/%s/%s' % (system, name)] = (library(compat / name.replace('EncoreApps16', 'EncoreApps17'), system + '/' + name), 0o755)
        texts.update({'usr/share/encore-lite/%s/%s' % (system, p.name): (p, 0o644) for p in sorted((compat / 'data').iterdir())})
    # TestFlight is left out. Non-extended builds also leave the App Store alone; the extended build
    # keeps the installer hook there for the compatibility switch.
    filter_ = WORK / 'EncoreInstaller.plist'; rules = plistlib.loads((ROOT / 'tweak/installer/EncoreInstaller.plist').read_bytes())
    drop = ('com.apple.TestFlight', 'TestFlight') if IOS26 else ('com.apple.AppStore', 'AppStore', 'com.apple.TestFlight', 'TestFlight')
    for names in rules['Filter'].values():
        for name in drop:
            if isinstance(names, list) and name in names: names.remove(name)
    filter_.write_bytes(plistlib.dumps(rules))
    files = {
        'usr/bin/encore-patch': (patch, 0o755),
        'usr/libexec/encore-lite/decrypt': (helper, 0o755),
        'usr/libexec/encore-lite/encore-decrypt': (wrapper, 0o755),
        'usr/libexec/encore-lite/hermes': (hermes, 0o755),
        'usr/libexec/encore-lite/widget-memory': (widgets, 0o755),
        **libraries, **texts,
        TWEAKS + 'EncoreInstaller.dylib': (hook, 0o755),
        TWEAKS + 'EncoreInstaller.plist': (filter_, 0o644),
        **{'Applications/EncoreLite.app/' + str(p.relative_to(control)): (p, 0o755 if p.name == 'EncoreLite' else 0o644) for p in sorted(control.rglob('*')) if p.is_file()},
        'usr/share/doc/encore-lite/LICENSE': (ROOT / 'LICENSE', 0o644),
        'usr/share/doc/encore-lite/THIRD_PARTY_NOTICES.md': (ROOT / 'THIRD_PARTY_NOTICES.md', 0o644),
        'usr/share/doc/encore-lite/ipadecrypt-LICENSE': (ROOT / 'third_party/ipadecrypt-helper/LICENSE', 0o644),
        **{'usr/share/doc/encore-lite/' + p.name: (p, 0o644) for p in sorted((ROOT / 'docs/licenses').iterdir())},
    }
    data = {JB + name: (path.read_bytes(), mode) for name, (path, mode) in files.items()}
    log = PREFIX + '/var/log/encore-patch.log'
    job = 'auto' if IOS26 else 'requests'
    data[JB + 'Library/LaunchDaemons/dev.px86.encore-lite17.requests.plist'] = (plistlib.dumps(dict(
        Label='dev.px86.encore-lite17.requests', ProgramArguments=[PREFIX + '/usr/bin/encore-patch', job], RunAtLoad=True, UserName='root',
        WatchPaths=[SYSTEM + '/var/containers/Bundle/Application', SYSTEM + '/private/var/tmp/encore-choices'], ProcessType='Interactive', EnablePressuredExit=False,
        StandardOutPath=log, StandardErrorPath=log, EnvironmentVariables={'PATH': '/usr/bin:/bin:/usr/sbin:/sbin'})), 0o644)
    data[JB + 'Library/LaunchDaemons/dev.px86.encore-lite17.widget-memory.plist'] = (plistlib.dumps(dict(
        Label='dev.px86.encore-lite17.widget-memory', ProgramArguments=[PREFIX + '/usr/libexec/encore-lite/widget-memory'], RunAtLoad=True, UserName='root',
        KeepAlive=True, ProcessType='Interactive', EnablePressuredExit=False,
        EnvironmentVariables={'PATH': '/usr/bin:/bin:/usr/sbin:/sbin'})), 0o644)
    if ROOTHIDE: assert not any(b'/var/jb' in data[n][0] for n in data if n.endswith('.plist')), 'a path of a rootless jailbreak'
    # hermes is upstream's prebuilt binary, copied byte for byte: its strings keep the
    # paths it was built at, which include /Users/. It is the only file allowed to.
    for name, (content, _mode) in data.items():
        if name == JB + 'usr/libexec/encore-lite/hermes':
            continue
        assert b'/Users/' not in content, 'a path of this computer in ' + name
    fill = lambda name: (HERE / 'package' / name).read_text().replace('@ROOT@', PREFIX).replace('@SYSTEM@', SYSTEM).replace('@ARCHITECTURE@', ARCHITECTURE)
    control_ = fill('control').rstrip('\n') + '\nInstalled-Size: %d\n' % (sum(len(d) for d, _ in data.values()) // 1024)
    meta = {'control': (control_.encode(), 0o644),
            'md5sums': (''.join('%s  %s\n' % (hashlib.md5(d).hexdigest(), n) for n, (d, _) in sorted(data.items())).encode(), 0o644),
            **{n: (fill(n).encode(), 0o755) for n in ('preinst', 'postinst', 'prerm', 'postrm')}}
    if IOS26:
        control_ = re.sub(r'(?m)^(Version: .*)$', rf'\1-ios26.{IOS26_REVISION}', control_)
        control_ = re.sub(r'(?ms)^Description: .*?(?=^Installed-Size:)', (
            'Description: Encore Lite for iOS 17.0 with experimental iOS 26 compatibility.\n'
            ' Automatically adapts newer apps and supplies SwiftUI and UIKit glass fallbacks.\n'
            ' Some apps and system features remain incompatible.\n'), control_)
        # decrypt.day is gone. Remove its old switch, which could still make the
        # App Store tweak or installer look for it, and reload the App Store.
        extra_post = (
            f'rm -f "{SYSTEM}/private/var/tmp/encore-decryptday.on" "{SYSTEM}/private/var/tmp/encore-decryptday.on.new"\n'
            'killall -9 AppStore 2>/dev/null || true\n'
        )
        post = meta['postinst'][0].decode().replace('\nexit 0', '\n' + extra_post + 'exit 0')
        meta['postinst'] = (post.encode(), 0o755)
    if CHOSEN and not RELEASE: control_ = re.sub(r'(?m)^(Version: .*)$', r'\1~test%d' % (time.time() // 60), control_)
    meta['control'] = (control_.encode(), 0o644)
    version = next(line[9:] for line in control_.splitlines() if line.startswith('Version: '))
    if IOS26:
        app_info = plistlib.loads(data[JB + 'Applications/EncoreLite.app/Info.plist'][0])
        assert version.split('~')[0] == f"{app_info['CFBundleShortVersionString']}-ios17.0-ios26.{app_info['CFBundleVersion']}"
        for target in SYSTEMS:
            lib = data[JB + f'usr/lib/encore-lite/{target}/EncoreApps16.dylib'][0]
            for selector in (b'glassButtonConfiguration', b'clearGlassButtonConfiguration',
                             b'prominentGlassButtonConfiguration', b'prominentClearGlassButtonConfiguration',
                             b'initWithContentView:', b'bottomAccessory', b'setBottomAccessory:',
                             b'setBottomAccessory:animated:', b'tabAccessoryEnvironment'):
                assert selector + b'\0' in lib, (target, selector)
    deb = b'!<arch>\n'
    for name, content in (('debian-binary', b'2.0\n'), ('control.tar.xz', archive(meta)), ('data.tar.xz', archive(data))):
        deb += ('%-16s%-12d%-6d%-6d%-8s%-10d`\n' % (name, TIME, 0, 0, '100644', len(content))).encode() + content + b'\n' * (len(content) % 2)
    out = OUT / ('dev.px86.encore-lite17_%s_%s.deb' % (version, ARCHITECTURE))
    out.write_bytes(deb)
    print('%s: %d files, %.1f MB' % (out, len(data), len(deb) / 1e6))


if __name__ == '__main__':
    main()
