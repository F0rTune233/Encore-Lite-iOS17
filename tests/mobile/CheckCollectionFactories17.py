"""Compile the factory and row-expansion code used by the iOS 17 overlay."""
from pathlib import Path
import platform
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
SHIMS = HERE.parents[1] / 'shims'


def source(real_swiftui):
    factory = (SHIMS / 'missing/swiftui/SmallTypes.swift').read_text(encoding='utf8')
    rows = (SHIMS / 'subviews/Sections.swift').read_text(encoding='utf8')
    factory = factory[factory.index('// MARK: - Builders'):factory.index('// MARK: The outline')]
    rows = rows[rows.index('private typealias Part'):rows.index('@MainActor private func subviews(of')]
    values = (SHIMS / 'subviews/SubviewCollections.swift').read_text(encoding='utf8')
    values = values[values.index('public protocol ContainerValueKey'):values.index('private struct ElementTraits')]
    scroll = (SHIMS / 'missing/swiftui/Scrolling.swift').read_text(encoding='utf8')
    start = scroll.index('public struct ScrollTargetBehaviorProperties:')
    scroll = scroll[start:scroll.index('@available(', start)]
    tags = (SHIMS / 'subviews/MobileModifiers.swift').read_text(encoding='utf8')
    tags = tags[tags.index('// Open the concrete tag type'):tags.index('#endif', tags.index('// Open the concrete tag type'))]
    tests = (HERE / 'ForEach17.swift').read_text(encoding='utf8')
    if not real_swiftui:
        factory = factory.replace('SwiftUI.', '')
    return '\n'.join([tests, factory, rows, values, scroll, tags])


if __name__ == '__main__':
    apple = platform.system() == 'Darwin'
    target = ['-target', platform.machine() + '-apple-macosx14.0'] if apple else []
    with tempfile.TemporaryDirectory() as tmp:
        binary = Path(tmp) / 'rows'
        subprocess.run(['swiftc', '-parse-as-library', '-DENCORE_IOS26', '-O', *target,
                        '-module-name', 'EncoreSwiftUIMissing', '-o', str(binary), '-'],
                       input=source(apple).encode(), check=True, timeout=90)
        subprocess.run([str(binary)], check=True, timeout=30)
