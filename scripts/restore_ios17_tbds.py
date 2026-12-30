"""Recover the reference from a local cache or a pinned, maintainer-supplied archive."""
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tarfile
import tempfile
from urllib.request import urlopen


def extract(source, destination, digest):
    if hashlib.sha256(source.read_bytes()).hexdigest() != digest.lower():
        raise ValueError('iOS 17 TBD archive SHA-256 mismatch')
    destination.mkdir(parents=True, exist_ok=True)
    names = set()
    with tarfile.open(source) as archive:
        for member in archive:
            if member.isdir():
                continue
            name = Path(member.name).name
            if (not member.isfile() or name in names or '/' in name or '\\' in name or ':' in name or
                    not (name.endswith('.tbd') or name == '_cache_images.txt')):
                raise ValueError('Unexpected or duplicate reference entry')
            names.add(name)
            with archive.extractfile(member) as stream, (destination / name).open('xb') as out:
                shutil.copyfileobj(stream, out)
    if 'libswiftDarwin.dylib.tbd' not in names or '_cache_images.txt' not in names:
        raise ValueError('Incomplete iOS 17 reference')


if __name__ == '__main__':
    if Path('build/ios17-cache/dyld_shared_cache_arm64e').is_file():
        subprocess.run([sys.executable, 'scripts/build_ios17_tbds.py'], check=True)
    else:
        url = os.environ.get('IOS17_TBDS_URL', '')
        digest = os.environ.get('IOS17_TBDS_SHA256', '')
        if not url.startswith('https://') or len(digest) != 64:
            sys.exit('Set IOS17_TBDS_URL and IOS17_TBDS_SHA256 for a verified .tar archive, or provide build/ios17-cache.')
        Path('build').mkdir(exist_ok=True)
        with tempfile.TemporaryDirectory(dir='build') as work:
            source = Path(work) / 'reference.tar'
            with urlopen(url, timeout=90) as data, source.open('wb') as out:
                shutil.copyfileobj(data, out)
            target = Path(work) / 'tbds'
            extract(source, target, digest)
            shutil.copytree(target, 'build/ios17_tbds', dirs_exist_ok=True)
