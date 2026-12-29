"""Check a thin arm64 Encore runtime against the iOS 17.0 platform.

Pass the library and either reference.py's have.txt or CI's ios17.0.idx.
An import absent from the baseline must be weak. Weak imports still need
runtime guards on any path that calls them.
"""
import hashlib
import struct
import sys
from pathlib import Path


def reference(path):
    if path.suffix == '.idx':
        data = path.read_bytes()
        if len(data) % 12:
            raise ValueError('Truncated iOS 17 platform index')
        available = {data[i:i + 12] for i in range(0, len(data), 12)}
        return lambda symbol: hashlib.sha256(symbol).digest()[:12] in available
    return set(path.read_bytes().splitlines()).__contains__


def verify(image, contains):
    if not contains(b'_OBJC_CLASS_$_UIView') or contains(b'_OBJC_CLASS_$_UIGlassEffect'):
        raise ValueError('Expected an iOS 17.0 platform index')
    magic, cpu, _, kind, commands = struct.unpack_from('<5I', image)
    if (magic, cpu, kind) != (0xfeedfacf, 0x100000c, 6):
        raise ValueError('Expected an arm64 Mach-O dylib')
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
    if not checked or required:
        raise ValueError('Unresolved required imports: ' + ', '.join(sorted(required)))
    return checked, optional


if __name__ == '__main__':
    verify(Path(sys.argv[1]).read_bytes(), reference(Path(sys.argv[2])))
