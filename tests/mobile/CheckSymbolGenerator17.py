"""Exercise the actual build-time catalog without relying on the host OS."""
from pathlib import Path
import plistlib
import re
import sys
from tempfile import TemporaryDirectory

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts"))
import build_symbol_fallbacks as symbols


def test():
    releases = {
        "early": {"iOS": "16.0"}, "native": {"iOS": "17.0.0"},
        "later": {"iOS": "17.1"}, "next": {"iOS": "26.0"}, "mac": {"macOS": "26.0"},
    }
    table = {"year_to_release": releases, "symbols": {
        "cloud": "early", "cloud.sun": "native", "cloud.sun.badge.add": "later",
        "cloud.sun.badge.sparkles": "next", "dashboard.mac": "mac",
    }}
    with TemporaryDirectory() as d:
        src = Path(d) / "name_availability.plist"
        dst = Path(d) / "symbols.inc"
        assert not symbols.build_for_ios17(dst, src)
        src.write_bytes(plistlib.dumps(table))
        assert symbols.build_for_ios17(dst, src)
        data = dst.read_text()
        pairs = re.findall(r'"([^"\\]+)\\0([^"\\]+)\\0"', data)
        names = dict(pairs)
        assert len(names) == len(pairs) and pairs == sorted(pairs) and len(pairs) > 2
        assert "cloud.sun" not in names
        assert names["cloud.sun.badge.add"] == names["cloud.sun.badge.sparkles"] == "cloud.sun"
        offsets = [int(n) for n in re.findall(r"\d+", data.split("EncoreFallbacks[] = {")[1])]
        assert len(offsets) == len(pairs)
        length = 0
        for n, (key, val) in enumerate(pairs):
            assert offsets[n] == length
            length += len(key.encode()) + len(val.encode()) + 2
        print("iOS 17 catalog baseline, newer hints, sort order and byte offsets passed")


if __name__ == "__main__":
    test()
