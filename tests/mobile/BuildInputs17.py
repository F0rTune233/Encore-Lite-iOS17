"""Exercise package and reference safeguards independently of the iOS SDK."""
import hashlib
import io
from pathlib import Path
import subprocess
import sys
import tarfile
import tempfile

sys.path.insert(0, 'scripts')
from restore_ios17_tbds import extract
from Inventory26 import graph_target, header_entries, swift26

assert graph_target(Path('iPhoneOS26.5.sdk')) == 'arm64-apple-ios26.5'
assert swift26.findall("""
@available(macOS 26, iOS 26.3, *)
@available(iOS 26.0, macOS 26, *)
@available(iOS, introduced: 26.5, deprecated: 27.0)
@available(iOS 17.0, macOS 26, *)
@available(iOS, introduced: 18, deprecated: 26)
@available(iOSApplicationExtension 26, *)
""") == ['26.3', '26.0', '26.5']

declarations = """
@property(nonatomic) BOOL sample API_AVAILABLE(ios(26.0));
@property(readonly,getter=isOK) BOOL ready API_AVAILABLE(ios(17.0));
- (void)update:(id)item forView:(id)view API_AVAILABLE(ios(17.1));
UIKIT_EXTERN NSString *const SampleKey API_AVAILABLE(ios(18.0));
"""
assert list(header_entries(declarations)) == [
    ('26.0','getter','sample'), ('26.0','setter','setSample:'),
    ('17.1','method','update:forView:'), ('18.0','extern','_SampleKey')]


with tempfile.TemporaryDirectory() as work:
    folder = Path(work)
    archive = folder / 'test.tar'
    with tarfile.open(archive, 'w') as tar:
        for name in ['_cache_images.txt', 'libswiftDarwin.dylib.tbd']:
            member = tarfile.TarInfo('ios17_tbds/' + name)
            member.size = 1
            tar.addfile(member, io.BytesIO(b'x'))
    try:
        extract(archive, folder / 'bad', '0' * 64)
        raise AssertionError('digest ignored')
    except ValueError:
        assert not (folder / 'bad').exists()
    extract(archive, folder / 'good', hashlib.sha256(archive.read_bytes()).hexdigest())
    assert (folder / 'good/libswiftDarwin.dylib.tbd').read_bytes() == b'x'

package = Path('tweak/ios17/package')
assert 'firmware (>= 17.0)' in (package / 'control').read_text()
for script in ('preinst', 'postinst', 'prerm', 'postrm'):
    subprocess.run(['/bin/sh', '-n', package / script], check=True)
pre = 'uname() { echo "$RELEASE"; return "$STATUS"; }\n' + (package / 'preinst').read_text()
for release in ('', '22.6.0', '23.x', '23.0.0', '23.2.0', '24.1.0', '25.0.0'):
    for status in (0, 1):
        run = subprocess.run(['/bin/sh', '-c', pre, 'preinst', 'install'],
                             env={'RELEASE': release, 'STATUS': str(status)}, capture_output=True)
        assert (run.returncode == 0) == (status == 0 and release in ('23.0.0', '23.2.0'))
assert 'GeminiDiag17.m' not in Path('tweak/ios17/build_compat.py').read_text()
print('Verified header candidates, reference checksum, unpacking, package scripts and firmware checks')
