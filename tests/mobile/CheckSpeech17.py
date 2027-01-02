"""Exercise the real speech overlay with deterministic substitutes for Apple frameworks.

No microphone, permissions, real recognition tasks or audio files are used.
"""
import subprocess
import tempfile
from pathlib import Path


def test_source():
    tests = Path(__file__).resolve().parent
    source = (tests.parents[1] / 'shims/missing/frameworks/Speech26.swift').read_text(encoding='utf-8')
    for disallowed in ('requestAuthorization(', 'AVAudioEngine(', 'AVAudioSession.', 'URLSession.', 'AVAudioRecorder('):
        if disallowed in source:
            raise RuntimeError('Unexpected side effect in the speech overlay: ' + disallowed)
    for framework in ('Speech', 'AVFAudio', 'CoreMedia'):
        source = source.replace('import ' + framework + '\n', '')
    # The simulated host has no conflicting SDK declarations, so module
    # selectors are unnecessary even on compilers predating ModuleSelector.
    source = source.replace('EncoreSpeech::', '').replace('Bundle.main', 'FakeBundle.main')
    return source + '\n' + (tests / 'Speech17.swift').read_text(encoding='utf-8')


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as directory:
        binary = Path(directory) / 'speech17test'
        subprocess.run(['swiftc', '-parse-as-library', '-module-name', 'EncoreSpeech',
                        '-o', str(binary), '-'], input=test_source().encode(), check=True, timeout=90)
        subprocess.run([str(binary)], check=True, timeout=25)
