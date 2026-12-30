"""Compatibility entry point for the iOS 17.0 RootHide build.

Uses the same prepared reference, runtime and package commands as the workflow.
See docs/IOS17.md for the Xcode and iOS 17.0 reference prerequisites.
"""
import argparse
from pathlib import Path
import subprocess
import sys


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--ios26', action='store_true', help='Include iOS 26 compatibility')
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1]
    extra = ['--ios26'] if args.ios26 else []
    subprocess.run([sys.executable, 'tweak/ios17/build_compat.py', '17.0',
                    'tweak/ios17/extra-wanted.txt', *extra], cwd=root, check=True)
    subprocess.run([sys.executable, 'tweak/ios17/package.py', '--roothide',
                    '--release', *extra, '17.0'], cwd=root, check=True)


if __name__ == '__main__':
    main()
