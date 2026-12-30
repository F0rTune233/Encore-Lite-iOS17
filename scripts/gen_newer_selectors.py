#!/usr/bin/env python3
"""Generate shims/mobile/NewerSelectors.inc: every Objective-C method the SDK's headers mark as added in iOS 16.1 to <until>.

AppSelectorGaps.m answers them with zero where an object does not have them, so that an app that sends one without checking
goes on instead of ending with "unrecognized selector". Sorted, because it is searched.

    python3 scripts/gen_newer_selectors.py                       # default: 16.1 .. <19.0
    python3 scripts/gen_newer_selectors.py --until 27.0          # include iOS 26 selectors
    python3 scripts/gen_newer_selectors.py --until 28.0          # include iOS 26-27 selectors
"""
import argparse
import os
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / 'shims/mobile/NewerSelectors.inc'
FROM, UNTIL = (16, 1), (19, 0)
AVAILABLE = re.compile(r'(?:API_AVAILABLE|NS_AVAILABLE_IOS|API_DEPRECATED(?:_WITH_REPLACEMENT)?|PK_API_AVAILABLE|WK_API_AVAILABLE)\s*\(.*?\bios\s*\(\s*(\d+)(?:\.(\d+))?')
LEVEL = re.compile(r'\b(?:NS|CF|API|UI)_\w*AVAILABLE_IOS\((\d+)[_.](\d+)\)')


def parse_version(text):
    m = re.fullmatch(r'(\d+)(?:\.(\d+))?', text.strip())
    if not m:
        raise argparse.ArgumentTypeError(f'expected major[.minor] version, got {text!r}')
    return (int(m[1]), int(m[2] or 0))


def format_range(from_ver, until_ver):
    lo = f'{from_ver[0]}.{from_ver[1]}'
    hi = str(until_ver[0] - 1) if until_ver[1] == 0 else f'<{until_ver[0]}.{until_ver[1]}'
    return f'iOS {lo} to {hi}'


def make_prefilter(from_ver, until_ver):
    max_major = until_ver[0] if until_ver[1] > 0 else until_ver[0] - 1
    majors = '|'.join(str(m) for m in range(from_ver[0], max_major + 1))
    return re.compile(rf'(?:\bios\s*|_IOS)\(\s*(?:{majors})(?=[._,\s)])')


def version(text):
    m = AVAILABLE.search(text) or LEVEL.search(text)
    return (int(m[1]), int(m[2] or 0)) if m else None


def newer(v, from_ver=FROM, until_ver=UNTIL):
    return bool(v) and from_ver <= v < until_ver


def strip(text):
    text = re.sub(r'/\*.*?\*/', ' ', text, flags=re.S)
    return re.sub(r'//[^\n]*', '', text)


def attributes_removed(text):
    # Availability and other macros, with their balanced parentheses.
    out, i = [], 0
    macro = re.compile(r'\b(?:[A-Z][A-Z0-9_]{3,}|__\w+__|__attribute__)\s*(\()?')
    while True:
        m = macro.search(text, i)
        if not m:
            return ''.join(out) + text[i:]
        out.append(text[i:m.start()])
        i = m.end()
        if m[1]:
            depth = 1
            while i < len(text) and depth:
                depth += {'(': 1, ')': -1}.get(text[i], 0)
                i += 1


def selectors(header, from_ver=FROM, until_ver=UNTIL, prefilter=None):
    text = strip(header.read_text(errors='replace'))
    if prefilter is None:
        prefilter = make_prefilter(from_ver, until_ver)
    if not prefilter.search(text):
        return
    for block in re.finditer(r'(?P<before>[^;}]{0,600}?)@(?:interface|protocol)\s+(?P<head>[^\n{;]*)(?P<body>.*?)@end', text, re.S):
        category = '(' in block['head'].split('<')[0]
        whole = version(block['before'].split('@end')[-1] + ' ' + block['head']) if category else None
        for item in re.finditer(r'(?:^|[;\n])\s*((?:[-+]\s*\(|@property).*?);', block['body'], re.S):
            declaration = item[1]
            v = version(declaration) or whole
            if not newer(v, from_ver, until_ver):
                continue
            plain = ' '.join(attributes_removed(declaration).split())
            if plain.startswith('@property'):
                m = re.match(r'@property\s*(?:\(([^)]*)\))?\s*(.*)$', plain)
                options, rest = m[1] or '', m[2]
                block_name = re.search(r'\(\s*\^\s*(?:_?\w+\s+)*(\w+)\s*\)', rest)
                name = block_name[1] if block_name else (re.findall(r'(\w+)\s*$', rest) or [None])[0]
                if not name:
                    continue
                getter = re.search(r'getter\s*=\s*(\w+)', options)
                yield getter[1] if getter else name
                if 'readonly' not in options:
                    setter = re.search(r'setter\s*=\s*([\w:]+)', options)
                    yield setter[1] if setter else 'set%s%s:' % (name[0].upper(), name[1:])
            else:
                rest = plain[plain.index('('):]
                depth = i = 0
                while i < len(rest):
                    depth += {'(': 1, ')': -1}.get(rest[i], 0)
                    i += 1
                    if not depth:
                        break
                rest = rest[i:]
                flat, depth = '', 0
                for ch in rest:
                    if ch == '(':
                        depth += 1
                    if not depth:
                        flat += ch
                    if ch == ')':
                        depth -= 1
                parts = re.findall(r'(\w+)?\s*:', flat)
                if parts:
                    yield ''.join((p or '') + ':' for p in parts)
                else:
                    m = re.match(r'\s*(\w+)', flat)
                    if m:
                        yield m[1]


def parse_args(argv=None):
    parser = argparse.ArgumentParser(description='Generate shims/mobile/NewerSelectors.inc from SDK headers.')
    parser.add_argument('--from', dest='from_ver', type=parse_version, default=FROM,
                        help='Inclusive lower iOS version bound (default: 16.1)')
    parser.add_argument('--until', dest='until_ver', type=parse_version, default=UNTIL,
                        help='Exclusive upper iOS version bound, e.g. 19.0, 27.0, 28.0 (default: 19.0)')
    parser.add_argument('--sdk', type=Path, default=None,
                        help='Override host SDK path (default: xcrun --show-sdk-path)')
    parser.add_argument('-o', '--output', type=Path, default=OUT,
                        help=f'Output file path (default: {OUT})')
    args = parser.parse_args(argv)
    if not args.from_ver < args.until_ver:
        parser.error('--from must be strictly less than --until')
    return args


def main(argv=None):
    args = parse_args(argv)
    sdk = args.sdk.resolve() if args.sdk else Path(subprocess.check_output(['xcrun', '--show-sdk-path'], text=True).strip())
    prefilter = make_prefilter(args.from_ver, args.until_ver)
    found = set()
    # WebKit is in the cryptex folder. EXTRA_SDK names an iPhoneOS SDK, for the frameworks a Mac does not have.
    extra = [Path(p) / 'System/Library/Frameworks' for p in os.environ.get('EXTRA_SDK', '').split(':') if p]
    for folder in (sdk / 'System/iOSSupport/System/Library/Frameworks', sdk / 'System/Library/Frameworks',
                   sdk / 'System/Cryptexes/OS/System/Library/Frameworks', *extra):
        if not folder.exists():
            continue
        for header in folder.rglob('*.h'):
            if any(p in header.parts for p in ('Matter.framework', 'AppKit.framework', 'Kernel.framework')):
                continue
            found |= {s for s in selectors(header, args.from_ver, args.until_ver, prefilter) if s}
    # What an init returns has to be an object, and a factory's result is used: only the listed ones are known to be safe.
    known = set(re.findall(r'"([^"]+)"', (ROOT / 'shims/mobile/AppSelectorGaps.inc').read_text()))
    found = {s for s in found if not s.startswith(('init', '__'))} | known
    content = (f'// Generated by scripts/gen_newer_selectors.py: methods added in {format_range(args.from_ver, args.until_ver)}, sorted.\n'
               + ''.join('    "%s",\n' % s for s in sorted(found, key=lambda s: s.encode())))
    with args.output.open('w', encoding='utf-8', newline='\n') as f:
        f.write(content)
    print(len(found), 'selectors,', len(found - known), 'beyond the surveyed ones')


if __name__ == '__main__':
    main()
