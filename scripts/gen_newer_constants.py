#!/usr/bin/env python3
"""Generate shims/mobile/NewerConstants.m: every constant that iOS 16.1 to <until> added to Apple's public C and Objective-C headers.

An app that names one gets it from the library, where older iOS does not have it, instead of a null address. The values are the
real ones, read from this Mac's own frameworks; one that macOS does not have gets its own name, which older iOS ignores as well.

    python3 scripts/gen_newer_constants.py iPhoneOS18.sdk                           # default: 16.1 .. <19.0
    python3 scripts/gen_newer_constants.py iPhoneOS26.sdk --until 27.0              # include iOS 26 constants
    python3 scripts/gen_newer_constants.py iPhoneOS27.sdk --until 28.0 --target arm64-apple-ios27.0
"""
import argparse
import json
import re
import subprocess
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / 'shims/mobile/NewerConstants.m'
FROM, UNTIL = (16, 1), (19, 0)
DEFAULT_TARGET = 'arm64-apple-ios18.0'
READER = r'''
#import <Foundation/Foundation.h>
#import <dlfcn.h>
int main(void) {
    char line[700];
    while (fgets(line, sizeof line, stdin)) {
        char framework[100], name[300], type[200], path[400]; int size; void *at = NULL;
        if (sscanf(line, "%99s %299s %d %199s", framework, name, &size, type) != 4) continue;
        for (NSString *form in @[@"/System/iOSSupport/System/Library/Frameworks/%s.framework/%s", @"/System/Library/Frameworks/%s.framework/%s",
                                 @"/System/iOSSupport/System/Library/PrivateFrameworks/%sCore.framework/%sCore"]) {
            snprintf(path, sizeof path, form.UTF8String, framework, framework);
            void *library = dlopen(path, RTLD_LAZY);
            if (library && (at = dlsym(library, name))) break;
        }
        if (!at) continue;
        if (type[0] == '@' || strstr(type, "CFString")) {
            id value = *(__unsafe_unretained id *)at;
            if (![value isKindOfClass:NSString.class]) { printf("%s\tO\t\n", name); continue; }
            NSData *json = [NSJSONSerialization dataWithJSONObject:@[value] options:0 error:NULL];
            printf("%s\tS\t%s\n", name, [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding].UTF8String);
        } else {
            printf("%s\tB\t", name);
            for (int i = 0; i < size; i++) printf("%02x", ((unsigned char *)at)[i]);
            printf("\n");
        }
        fflush(stdout);
    }
}
'''


def parse_version(text):
    m = re.fullmatch(r'(\d+)(?:\.(\d+))?', text.strip())
    if not m:
        raise argparse.ArgumentTypeError(f'expected major[.minor] version, got {text!r}')
    return (int(m[1]), int(m[2] or 0))


def format_range(from_ver, until_ver):
    lo = f'{from_ver[0]}.{from_ver[1]}'
    hi = str(until_ver[0] - 1) if until_ver[1] == 0 else f'<{until_ver[0]}.{until_ver[1]}'
    return f'iOS {lo} to {hi}'


def resolve_target(sdk, from_ver, until_ver, explicit_target=None):
    if explicit_target:
        return explicit_target
    if until_ver == UNTIL:
        return DEFAULT_TARGET
    m = re.search(r'iPhoneOS(\d+\.\d+)', sdk.name)
    if m:
        return 'arm64-apple-ios' + m[1]
    settings = sdk / 'SDKSettings.json'
    if settings.is_file():
        m = re.match(r'\d+\.\d+', str(json.loads(settings.read_text()).get('Version', '')))
        if m:
            return 'arm64-apple-ios' + m[0]
    major = max(until_ver[0] - (1 if until_ver[1] == 0 else 0), from_ver[0])
    return f'arm64-apple-ios{major}.0'


def imports(framework):
    headers = framework / 'Headers'
    umbrella = headers / (framework.stem + '.h')
    return ''.join('#import <%s/%s>\n' % (framework.stem, h.relative_to(headers)) for h in ([umbrella] if umbrella.exists() else sorted(headers.rglob('*.h'))))


def declared(framework, clang_cmd, from_ver=FROM, until_ver=UNTIL):
    """Names of the framework's newer constants. Clang prints each declaration on a line of its own, with its availability."""
    text = subprocess.run([*clang_cmd, '-fsyntax-only', '-Xclang', '-ast-print', '-'], input=imports(framework), capture_output=True, text=True, errors='replace').stdout
    names = set()
    for line in text.split('\n'):
        level = re.search(r'availability\(ios, introduced=(\d+)(?:\.(\d+))?', line)
        if not level or not from_ver <= (int(level[1]), int(level[2] or 0)) < until_ver or line[:1] in ' \t@':
            continue
        plain = re.sub(r'__attribute__\(\((?:[^()]|\([^()]*\))*\)\)\s*', '', line).strip().rstrip(';').strip()
        name = re.match(r'extern\s+(?:.*?[\s*])(\w+)$', plain)
        if name and '(' not in plain and '{' not in plain:
            names.add(name[1])
    return framework, names


def typed(framework, names, clang_cmd):
    """name -> (encoding, size), leaving out what does not compile for iOS."""
    head, left = imports(framework), sorted(names)
    while left:
        source = head + '\n' + ''.join('__attribute__((used)) static const char e_%s[]=@encode(__typeof__(%s));__attribute__((used)) static const int z_%s=sizeof(%s);\n'
                                       % (n, n, n, n) for n in left)
        done = subprocess.run([*clang_cmd, '-S', '-O0', '-', '-o', '-'], input=source, capture_output=True, text=True, errors='replace')
        if not done.returncode:
            break
        first = head.count('\n') + 2
        bad = {left[int(n) - first] for n in re.findall(r'^<stdin>:(\d+):\d+: error', done.stderr, re.M) if int(n) >= first}
        if not bad:
            raise SystemExit('%s: %s' % (framework.stem, done.stderr[:400]))
        left = [n for n in left if n not in bad]
    result = {}
    for name in left:
        encoding = re.search(r'^_e_%s:[^\n]*\n\s*\.(\w+)\s+(.*)$' % name, done.stdout, re.M)
        size = re.search(r'^_z_%s:[^\n]*\n\s*\.long\s+(\d+)' % name, done.stdout, re.M)
        value = chr(int(encoding[2].split()[0])) if encoding[1] == 'byte' else encoding[2].strip('"')
        result[name] = (value, int(size[1]))
    return framework.stem, result


def parse_args(argv=None):
    parser = argparse.ArgumentParser(description='Generate shims/mobile/NewerConstants.m from an iPhoneOS SDK.')
    parser.add_argument('sdk', type=Path, help='Path to iPhoneOS*.sdk')
    parser.add_argument('--from', dest='from_ver', type=parse_version, default=FROM,
                        help='Inclusive lower iOS version bound (default: 16.1)')
    parser.add_argument('--until', dest='until_ver', type=parse_version, default=UNTIL,
                        help='Exclusive upper iOS version bound, e.g. 19.0, 27.0, 28.0 (default: 19.0)')
    parser.add_argument('--target', default=None,
                        help='Clang target triple (default: arm64-apple-ios18.0 for default range, or inferred from SDK)')
    parser.add_argument('-o', '--output', type=Path, default=OUT,
                        help=f'Output file path (default: {OUT})')
    args = parser.parse_args(argv)
    if not args.from_ver < args.until_ver:
        parser.error('--from must be strictly less than --until')
    return args


def main(argv=None):
    args = parse_args(argv)
    sdk = args.sdk.resolve()
    target = resolve_target(sdk, args.from_ver, args.until_ver, args.target)
    clang_cmd = ['clang', '-x', 'objective-c', '-isysroot', str(sdk), '-target', target, '-fblocks', '-w', '-ferror-limit=0']

    frameworks = [f for f in sorted((sdk / 'System/Library/Frameworks').glob('*.framework')) if (f / 'Headers').exists() and f.stem != 'ARKit']
    with ThreadPoolExecutor(8) as pool:
        exported = set()        # wherever: UIKit's own names, for one, are in the private UIKitCore
        for listing in pool.map(lambda path: set(re.findall(r'[\w$]+', path.read_text(errors='replace'))), [t for t in sdk.rglob('*.tbd') if t.is_file()]):
            exported |= listing
        found, seen = {}, set()
        for framework, names in pool.map(lambda fw: declared(fw, clang_cmd, args.from_ver, args.until_ver), frameworks):     # an umbrella header brings in others' declarations: first come, first served
            found[framework] = {n for n in names - seen if '_' + n in exported}
            seen |= names
        kinds = dict(pool.map(lambda pair: typed(pair[0], pair[1], clang_cmd), [(f, n) for f, n in found.items() if n]))
    with tempfile.TemporaryDirectory() as work:
        source, tool = Path(work, 'read.m'), Path(work, 'read')
        source.write_text(READER)
        mac = subprocess.check_output(['xcrun', '--show-sdk-path'], text=True).strip()
        subprocess.run(['clang', '-target', 'arm64-apple-ios17.0-macabi', '-isysroot', mac, '-iframework', mac + '/System/iOSSupport/System/Library/Frameworks',
                        '-fobjc-arc', '-framework', 'Foundation', str(source), '-o', str(tool)], check=True)
        wanted = ''.join('%s %s %d %s\n' % (f, n, size, kind) for f, names in kinds.items() for n, (kind, size) in names.items())
        values = {}
        for line in subprocess.run([str(tool)], input=wanted, capture_output=True, text=True).stdout.splitlines():
            name, form, value = line.split('\t', 2)
            values[name] = json.loads(value)[0] if form == 'S' else bytes.fromhex(value) if form == 'B' else None

    lines, seen, unknown = [], set(), []
    for framework, names in kinds.items():
        lines.append('// ' + framework)
        for name, (kind, size) in sorted(names.items()):
            if name in seen:
                continue
            seen.add(name)
            value = values.get(name)
            if name in values and value is None:        # an object of another kind
                continue
            if kind == '@' or 'CFString' in kind:
                if value is None:
                    unknown.append(name)
                lines.append('S(%s, @%s)' % (name, json.dumps(value if isinstance(value, str) else name, ensure_ascii=True)))
            else:
                if value is None:
                    unknown.append(name)
                lines.append('B(%s, %s)' % (name, ', '.join('0x%02x' % b for b in (value or bytes(size)))))
        if lines[-1].startswith('//'):
            lines.pop()
    content = (f"// Generated by scripts/gen_newer_constants.py. Constants that {format_range(args.from_ver, args.until_ver)} added to Apple's public headers.\n"
               '#import <Foundation/Foundation.h>\n\n'
               '// Under names of their own here: the headers already declare the real ones.\n'
               '#define S(name, text) extern NSString *const c_##name __asm__("_" #name); __attribute__((visibility("default"))) NSString *const c_##name = text;\n'
               '#define B(name, ...) extern const unsigned char c_##name[] __asm__("_" #name); __attribute__((visibility("default"), aligned(16))) const unsigned char c_##name[] = {__VA_ARGS__};\n'
               + '\n'.join(lines) + '\n')
    with args.output.open('w', encoding='utf-8', newline='\n') as f:
        f.write(content)
    print('%d constants, %d of them unknown to macOS: %s' % (len(seen), len(unknown), ' '.join(unknown[:12])))


if __name__ == '__main__':
    main()
