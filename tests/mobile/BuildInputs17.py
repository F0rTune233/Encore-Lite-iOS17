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
print('Verified iOS 17 reference checksum, unpacking, package scripts and firmware checks')
