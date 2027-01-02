"""Check the arm64 runtime or the entire RootHide package against iOS 17.0.

Pass a dylib or .deb and either reference.py's have.txt or CI's ios17.0.idx.
Reject missing imports of either strength. The only permitted weak references
outside the target are reviewed Swift protocol entries absent from iOS 17.
A default witness may remain weak only with its absent requirement.

The prebuilt hermes binary in the package is checked by its pinned SHA-256 and
Mach-O shape instead: it is a thin arm64 iOS executable targeting iOS 13.0.
"""
import hashlib
import io
import plistlib
import struct
import sys
import tarfile
from pathlib import Path


def reference(path):
    if path.suffix == '.idx':
        data = path.read_bytes()
        if len(data) % 12:
            raise ValueError('Truncated iOS 17 platform index')
        available = {data[i:i + 12] for i in range(0, len(data), 12)}
        return lambda symbol: hashlib.sha256(symbol).digest()[:12] in available
    return set(path.read_bytes().splitlines()).__contains__


# On 17.0 Swift skips resilient witness entries for absent requirements.
# A non-null stand-in for a descriptor outside the protocol is invalid.
# Constrain the exact protocol/version pairs instead of accepting a suffix.
WITNESS_REQUIREMENTS = {
    '_$s10AppIntents0A6IntentP14supportedModesAA0cE0VvgZTq',
    '_$s6Charts12ChartContentP05_makebC07content6inputsAA01_bC7OutputsV7SwiftUI11_GraphValueVyxG_AA01_bC6InputsVtFZTq',
    '_$s6Charts12ChartContentP06_chartC5Count6inputsSiSgAA01_bC6InputsV_tFZTq',
    '_$s6Charts12ChartContentP08_collectbC07content6inputsAA01_bC14CollectOutputsVx_AA01_bcG6InputsVtFZTq',
    '_$s7SwiftUI20ScrollTargetBehaviorP10properties7contextAA0cdE10PropertiesVAA0cdeH7ContextV_tFTq',
}
METADATA_ONLY = {
    '_$s6Charts8AxisMarkP08_collectbC0yAA01_bC14CollectOutputsVx_AA01_bcE6InputsVtFZTq',
    '_$s7SwiftUI20ScrollTargetBehaviorP18_updateEnvironment_7contextyAA0G6ValuesVz_AA01_cdeG7ContextVtFTq',
    '_$ss17FixedWidthIntegerP2amoiyxx_xtFZTq',
    # AssociatedWitness17.c looks up AppContext from the concrete conformance.
    '_$s10AppContext0A7Intents19CameraCaptureIntentPTl',
}

# hermes is upstream's prebuilt decryptor: it targets iOS 13.0 and carries its own
# code signature and imports. Its exact bytes are pinned, so check the digest and
# the Mach-O shape rather than the iOS 17.0 minos and import rules.
HERMES = 'usr/libexec/encore-lite/hermes'
HERMES_SHA256 = 'a06ec2cd4f461cfaca462542a2c9094f7c62883a4a3960b97b351de233727d82'


def check_optional(optional, runtime):
    reviewed = set()
    if runtime:
        reviewed.update(WITNESS_REQUIREMENTS | METADATA_ONLY)
        for descriptor in WITNESS_REQUIREMENTS & optional:
            reviewed.add(descriptor[:-2].replace('P', 'PAAE', 1))
    unexpected = optional - reviewed
    if unexpected:
        raise ValueError('Unresolved weak imports require a fallback or ABI review: ' +
                         ', '.join(sorted(unexpected)))


def verify(image, contains, *, executable=False, reexport=False, runtime=False):
    if not contains(b'_OBJC_CLASS_$_UIView') or contains(b'_OBJC_CLASS_$_UIGlassEffect'):
        raise ValueError('Expected an iOS 17.0 platform index')
    magic, cpu, _, kind, commands = struct.unpack_from('<5I', image)
    if (magic, cpu, kind) != (0xfeedfacf, 0x100000c, 2 if executable else 6):
        raise ValueError('Unexpected Mach-O header or architecture')
    offset, target, table = 32, None, None
    for _ in range(commands):
        cmd, size = struct.unpack_from('<II', image, offset)
        if cmd == 0x32:  # LC_BUILD_VERSION
            target = struct.unpack_from('<II', image, offset + 8)
        if cmd == 2:  # LC_SYMTAB
            table = struct.unpack_from('<4I', image, offset + 8)
        offset += size
    if target != (2, 17 << 16) or not table:
        raise ValueError(f'Expected iOS 17.0 and a symbol table, got {target}')
    symbols, count, strings, length = table
    required, optional = set(), set()
    checked = 0
    for i in range(count):
        name, flags, _, desc, _ = struct.unpack_from('<IBBHQ', image, symbols + i * 16)
        if flags != 1:  # N_UNDF | N_EXT
            continue
        start = strings + name
        symbol = image[start:image.index(b'\0', start, strings + length)]
        checked += 1
        if not contains(symbol):
            (optional if desc & 0x40 else required).add(symbol.decode())  # N_WEAK_REF
    print(f'iOS 17.0 imports checked: {checked}, absent weak: {len(optional)}, absent strong: {len(required)}')
    for name in sorted(optional):
        print('Weak import outside iOS 17.0:', name)
    if (not checked and not reexport) or required:
        raise ValueError('Unresolved required imports: ' + ', '.join(sorted(required)))
    check_optional(optional, runtime)
    return checked, optional


def slices(data):
    if data[:4].hex() not in ('cafebabe', 'cafebabf'):
        yield data
        return
    arch = struct.Struct('>IIQQII' if data[:4].hex() == 'cafebabf' else '>5I')
    count, = struct.unpack_from('>I', data, 4)
    if not count:
        raise ValueError('Empty universal binary')
    for i in range(count):
        offset, size = arch.unpack_from(data, 8 + i * arch.size)[2:4]
        yield data[offset:offset + size]


def data_archive(path):
    # MinGW ar writes in text mode and corrupts compressed streams.
    with path.open('rb') as package:
        if package.read(8) != b'!<arch>\n':
            raise ValueError('Expected a Debian archive')
        while header := package.read(60):
            if len(header) != 60 or header[-2:] != b'`\n':
                raise ValueError('Invalid Debian member')
            size = int(header[48:58])
            if header[:16].strip().rstrip(b'/') == b'data.tar.xz':
                return package.read(size)
            package.seek(size + size % 2, 1)
    raise ValueError('Missing data.tar.xz')


def verify_hermes(data):
    if hashlib.sha256(data).hexdigest() != HERMES_SHA256:
        raise ValueError('Unexpected hermes SHA-256')
    magic, cpu, _, kind, commands = struct.unpack_from('<5I', data)
    if (magic, cpu, kind) != (0xfeedfacf, 0x100000c, 2):
        raise ValueError('Expected a thin arm64 Mach-O executable for hermes')
    offset, builds = 32, []
    for _ in range(commands):
        cmd, size = struct.unpack_from('<II', data, offset)
        if cmd == 0x32:  # LC_BUILD_VERSION
            builds.append(struct.unpack_from('<II', data, offset + 8))
        offset += size
    if len(builds) != 1 or builds[0][0] != 2 or builds[0][1] > 17 << 16:
        raise ValueError(f'Expected hermes to target iOS 17.0 or earlier, got {builds}')
    print('hermes: prebuilt arm64 iOS executable, SHA-256 verified')


def verify_package(path, contains):
    archive = data_archive(path)
    expected = {
        'Applications/EncoreLite.app/EncoreLite',
        'Library/MobileSubstrate/DynamicLibraries/EncoreInstaller.dylib',
        'usr/bin/encore-patch', 'usr/libexec/encore-lite/widget-memory',
        'usr/libexec/encore-lite/encore-decrypt',
        'usr/libexec/encore-lite/decrypt', 'usr/lib/encore-lite/17.0/EncoreApps16.dylib', HERMES,
    }
    overlays = {f'usr/lib/encore-lite/17.0/libswift_{name}.dylib'
                for name in ('errno', 'signal', 'stdio')}
    expected |= overlays
    plist = 'Applications/EncoreLite.app/Info.plist'
    expected.add(plist)
    with tarfile.open(fileobj=io.BytesIO(archive), mode='r:xz') as package:
        for member in package:
            if not member.isfile():
                continue
            name = member.name.removeprefix('./')
            if name.startswith('usr/lib/encore-lite/') and not name.startswith('usr/lib/encore-lite/17.0/'):
                raise ValueError('Unexpected platform directory: ' + name)
            data = package.extractfile(member).read()
            if name == plist:
                if plistlib.loads(data).get('MinimumOSVersion') != '17.0':
                    raise ValueError('Unexpected app minimum OS')
            elif name == HERMES:
                print('Checking', name)
                verify_hermes(data)
            elif name in expected or data[:4].hex() in ('cffaedfe', 'cafebabe', 'cafebabf'):
                for image in slices(data):
                    print('Checking', name)
                    verify(image, contains, executable=not name.endswith('.dylib'), reexport=name in overlays,
                           runtime=name == 'usr/lib/encore-lite/17.0/EncoreApps16.dylib')
            expected.discard(name)
    if expected:
        raise ValueError('Missing package members: ' + ', '.join(sorted(expected)))


if __name__ == '__main__':
    path = Path(sys.argv[1])
    contains = reference(Path(sys.argv[2]))
    if path.suffix == '.deb':
        verify_package(path, contains)
    else:
        verify(path.read_bytes(), contains, runtime=path.name in {"EncoreApps16.dylib", "EncoreApps17.dylib"})
