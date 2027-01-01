"""Inventory iOS 26+ SDK declarations and selectors without shipping Apple headers.
Declarations, Swift ABI symbols, and runtime behavior are different measurements.
"""
from collections import Counter
from bisect import bisect_left
import csv
import json
from pathlib import Path
import re
import subprocess
import tempfile

# iOS may follow any of the other platforms. Do not count macOS, Catalyst,
# extension-only availability or a deprecation version as an introduction.
swift26 = re.compile(r'@available\(\s*(?:[^(),]*,\s*)*?iOS(?:\s+|\s*,\s*introduced\s*:\s*)((?:2[6-9]|[3-9]\d)(?:\.\d+)*)(?=[,\s)])')
objc26 = re.compile(r'\b(?:API_AVAILABLE|NS_AVAILABLE_IOS|NS_SWIFT_UI_ACTOR_API_AVAILABLE)\s*\((?:[^;{}]{0,280}?\bios\s*\(\s*)?((?:2[6-9]|[3-9]\d)(?:\.\d+)*)(?=[,\s)])')
later_hint = re.compile(r'(?<!\d)(?:17\.\d|(?:18|2[6-9]|[3-9]\d)(?!\d))')
post26_hint = re.compile(r'(?<!\d)(?:2[6-9]|[3-9]\d)(?!\d)')
name_re = re.compile(r'\b(?:func|var|let|struct|enum|class|protocol|typealias|extension|case|actor|subscript|init)\s*([_\w.]+)?')
def table(out, name, header, rows):
    with (out / name).open('w', newline='', encoding='utf-8') as f:
        w = csv.writer(f, delimiter='\t')
        w.writerow(header)
        w.writerows(rows)

# Keep the runtime allowlist separate. A selector name alone cannot tell
# us its ABI, which class receives it or whether it must invoke a completion.
later = re.compile(r'\b(?:API_AVAILABLE|UIKIT_AVAILABLE|NS_SWIFT_UI_ACTOR_API_AVAILABLE|WK_API_AVAILABLE)\s*\([^;{}]{0,240}?\bios\s*\(\s*((?:17|18|2[6-9]|[3-9]\d)(?:\.\d+)*)(?=[,\s)])')
property_name = re.compile(r'@property\s*(?:\(([^)]*)\))?[^;]+?\b(\w+)\s*$')
constant_name = re.compile(r'(?:\bextern\b|\b\w*_EXPORT\b|\b\w*_EXTERN\b)[^;{}()]*?\b(\w+)\s*$')


def header_entries(text):
    for match in later.finditer(text):
        version = match[1]
        if version.startswith("17") and not any(int(part) for part in version.split('.')[1:]):
            continue
        pos = match.start()
        start = max(text.rfind(';', max(0,pos-1200), pos), text.rfind('}', max(0,pos-1200), pos), pos-1200)
        body = text[start+1:pos]
        prop = property_name.search(body)
        if prop:
            options, name = prop[1] or '', prop[2]
            getter = re.search(r'getter\s*=\s*(\w+)', options)
            yield version, 'getter', getter[1] if getter else name
            if 'readonly' not in options:
                setter = re.search(r'setter\s*=\s*([\w:]+)', options)
                yield version, 'setter', setter[1] if setter else 'set'+name[0].upper()+name[1:]+':'
            continue
        declaration = re.search(r'(?:^|\n)\s*[-+]\s*\([^)]*\)\s*(\w+)(.*)$', body, re.S)
        if declaration:
            labels = re.findall(r'\b(\w+)\s*:', declaration[1] + declaration[2])
            yield version, 'method', ''.join(s+':' for s in labels) if labels else declaration[1]
            continue
        constant = constant_name.search(body)
        if constant:
            yield version, 'extern', '_'+constant[1]


def scan(sdk, out, native=(), shim=()):
    counts = Counter()
    candidates = set()
    zero = set(re.findall(r'"([^"]+)"', Path('shims/mobile/NewerSelectors.inc').read_text()))
    rows = set()
    for folder in ['System/Library/Frameworks', 'System/Library/SubFrameworks', 'usr/lib/swift', 'usr/include']:
        root = sdk / folder
        if not root.exists(): continue
        for path in root.rglob('*'):
            sw = path.suffix == '.swiftinterface'
            if not (sw or path.suffix == '.h') or not path.is_file(): continue
            if sw and ('.private.' in path.name or '.package.' in path.name): continue
            if sw and path.name.startswith('arm64e-') and path.with_name(path.name.replace('arm64e-', 'arm64-', 1)).exists(): continue
            if 'PrivateHeaders' in path.parts: continue
            mod = next((x.split('.')[0] for x in path.parts if x.endswith(('.framework','.swiftmodule'))), 'C')
            text = path.read_text(errors='replace')
            counts['swiftFiles' if sw else 'headers'] += 1
            if not sw and later_hint.search(text):
                for version, kind, name in header_entries(text):
                    if kind == 'extern':
                        evidence = 'native' if name in native else 'export' if name in shim else 'review'
                    else:
                        evidence = 'legacy-table-name' if name in zero else 'check-receiver'
                    candidates.add((mod,version,kind,name,path.name,evidence))
            if not post26_hint.search(text): continue
            breaks = [m.start() for m in re.finditer('\n',text)]
            if sw:
                for m in swift26.finditer(text):
                    block = text[m.end():m.end()+950]
                    decl = name_re.search(block)
                    if decl:
                        token = decl[0].strip()
                        rows.add((mod, 'swift', m[1], token, path.name, bisect_left(breaks,m.start())+1))
            else:
                for m in objc26.finditer(text):
                    line = bisect_left(breaks,m.start())+1
                    start = max(text.rfind(';',0,m.start()), text.rfind('}',0,m.start()),m.start()-750)
                    body = text[start+1:m.start()]
                    method = re.search(r'[-+]\s*\([^)]*\)\s*(\w+)(.*)$',body,re.S)
                    prop = re.search(r'@property\b[^;]+?\b(\w+)\s*$',body)
                    if method:
                        labels = re.findall(r'\b(\w+)\s*:',method[1]+method[2])
                        token = ''.join(s+':' for s in labels) if labels else method[1]
                        kind = 'selector'
                    elif prop:
                        token,kind = prop[1],'property'
                    else:
                        decl = re.search(r'@(?:interface|protocol)\s+(\w+)',text[m.end():m.end()+260])
                        token,kind = (decl[1] if decl else '-'),'other'
                    rows.add((mod,kind,m[1],token,path.name,line))
    table(out, 'annotations.tsv', ['module','kind','iOS','candidate','file','line'], sorted(rows))
    table(out, 'later-objc.tsv', ['module','iOS','kind','name','header','nameEvidence'], sorted(candidates))
    counts['laterObjcCandidates'] = len(candidates)
    print('SDK availability markers',len(rows),dict(counts))
    return dict(counts, annotations=len(rows))

def graph_target(sdk):
    version = re.search(r'iPhoneOS((?:2[6-9]|[3-9]\d)\.\d+)', sdk.name)
    if version:
        return 'arm64-apple-ios' + version[1]
    settings = sdk / 'SDKSettings.json'
    if settings.is_file():
        match = re.match(r'(?:2[6-9]|[3-9]\d)(?:\.\d+)?', str(json.loads(settings.read_text()).get('Version', '')))
        if match:
            ver = match[0]
            return 'arm64-apple-ios' + (ver if '.' in ver else ver + '.0')
    return 'arm64-apple-ios26.0'


GRAPH_MODULES = 'UIKit PhotosUI Symbols SwiftUICore SwiftUI SwiftData Charts WidgetKit MapKit StoreKit AppIntents AuthenticationServices TipKit'.split()


def graph_evidence(ident, native, shim):
    if not ident.startswith('s:'):
        return 'check-objc-or-inline'
    key = '_$s'+ident[2:]
    choices = {key+suffix for suffix in ('','Ma','Mn','Mp','vg','vs','QOMQ','Tj')}
    if key.endswith('p'): choices.update([key[:-1]+'g',key[:-1]+'s'])
    if key.endswith('cfc'): choices.add(key[:-1]+'C')
    if key.endswith('vpZ'): choices.add(key[:-2]+'gZ')
    if key.endswith('vp'): choices.add(key[:-1]+'g')
    choices.update(k.replace('14CoreFoundation7CGFloat','12CoreGraphics7CGFloat') for k in list(choices))
    return 'system' if choices & native else 'compat' if choices & shim else 'review'


def graph_manifest(sdk):
    # Only the public Apple declaration names are stable across builds.
    # Never cache SDK headers, the current shim exports or a coverage decision.
    version = subprocess.check_output(['xcrun','swiftc','--version'], text=True).strip()
    build = subprocess.check_output(['xcrun','--sdk','iphoneos','--show-sdk-build-version'], text=True).strip()
    return {'schema': 1, 'target': graph_target(sdk), 'swift': version, 'sdk': build}


def cached_rows(path, manifest):
    try:
        record = json.loads(path.read_text(encoding='utf8'))
        if record['manifest'] != manifest: return None
        rows = record['rows']
        if not isinstance(rows, list) or not rows: return None
        if not all(isinstance(r, list) and len(r) == 3 and all(isinstance(x, str) for x in r) for r in rows):
            return None
        return rows
    except (OSError, KeyError, ValueError, TypeError):
        return None


def extract_graph(mod, sdk, directory, skip):
    directory.mkdir()
    command = ['xcrun','swift-symbolgraph-extract','-module-name',mod,'-sdk',str(sdk),
               '-target',graph_target(sdk),'-output-dir',str(directory),
               '-minimum-access-level','public','-skip-inherited-docs']
    if skip: command.append('-skip-synthesized-members')
    p = subprocess.run(command, capture_output=True, text=True, timeout=300)
    if p.returncode: raise ValueError(p.stderr[-300:] or f'extractor exit {p.returncode}')
    files = list(directory.glob('*.symbols.json'))
    if not files: raise ValueError('missing symbol graph')
    result = set()
    for file in files:
        for sym in json.loads(file.read_bytes()).get('symbols', []):
            v = next((a.get('introduced',{}) for a in sym.get('availability',[])
                      if a.get('domain') == 'iOS' and a.get('introduced')), {})
            major = v.get('major')
            if not isinstance(major, int) or major < 26: continue
            result.add((f"{major}.{v.get('minor',0)}", '.'.join(sym.get('pathComponents',[])), sym['identifier']['precise']))
    return sorted(result)


def graphs(sdk, out, native, shim):
    # A cold first module can time out while Xcode compiles imported SDK
    # modules. Give it a clean output directory after the other extractions.
    cache = Path('build/ios17/sdk-graph-cache')
    cache.mkdir(parents=True, exist_ok=True)
    manifest = graph_manifest(sdk)
    rows, status, hits = set(), {}, []
    helper = subprocess.run(['xcrun','swift-symbolgraph-extract','-help'], capture_output=True, text=True)
    skip = '-skip-synthesized-members' in helper.stdout + helper.stderr
    with tempfile.TemporaryDirectory() as d:
        for attempt in range(2):
            pending = [mod for mod in GRAPH_MODULES if status.get(mod) != 'ok']
            for mod in pending:
                path = cache / (mod + '.json')
                try:
                    entries = cached_rows(path, manifest)
                    if entries is not None:
                        hits.append(mod)
                    else:
                        entries = extract_graph(mod, sdk, Path(d)/f'{mod}-{attempt}', skip)
                        if entries:
                            path.write_text(json.dumps({'manifest': manifest, 'rows': entries}), encoding='utf8')
                    for version, name, ident in entries:
                        rows.add((mod,version,name,graph_evidence(ident,native,shim),ident))
                    status[mod] = 'ok'
                except (OSError, ValueError, KeyError, subprocess.TimeoutExpired) as error:
                    status[mod] = type(error).__name__ + ' ' + str(error)[-180:]
                print('Symbol graph',mod,status[mod], 'cache' if mod in hits else f'attempt {attempt+1}',flush=True)
    table(out,'frameworks.tsv',['module','iOS','api','nameEvidence','usr'],sorted(rows))
    print('Public API inventory',len(rows),status)
    return dict(modules=status, graphTarget=graph_target(sdk), publicRows=len(rows), cachedModules=sorted(hits))

if __name__=='__main__':
    sdk = Path(subprocess.check_output(['xcrun','--sdk','iphoneos','--show-sdk-path'], text=True).strip())
    out = Path('ios26-inventory')
    out.mkdir(exist_ok=True)
    ref = Path('build/ios17/ref/17.0')
    native = set((ref/'have.txt').read_text().splitlines())
    shim = set((ref/'compat/exports').read_text().splitlines())
    all_sdk = set(Path('build/ios17/sdk.txt').read_text().splitlines())
    totals = dict(sdk=sdk.name, tbdSymbols=len(all_sdk), native=len(native), exports=len(shim),
                  sdkOutside17=len(all_sdk-native), sdkSuppliedByShim=len((all_sdk-native)&shim))
    del all_sdk
    omissions = [(log.parent.name, line) for log in (ref/'compat').glob('*/log')
                 for line in log.read_text(errors='replace').splitlines() if line.strip()]
    table(out,'omissions.tsv',['module','droppedDeclaration'],sorted(omissions))
    totals['overlayLogLines'] = len(omissions)
    totals['alreadyProvided'] = sum(line.endswith(' | in the system') for _, line in omissions)
    counts = Counter((module, line.split(':')[0], line.rpartition(' | ')[2]) for module,line in omissions)
    table(out, 'omission-reasons.tsv', ['module','file','reason','count'],
          [(module,name,reason,n) for (module,name,reason),n in counts.most_common()])
    totals.update(scan(sdk, out, native, shim))
    totals.update(graphs(sdk, out, native, shim))
    (out/'summary.json').write_text(json.dumps(totals,ensure_ascii=False,indent=2))
