"""A cache hit must still re-evaluate every identifier against this build."""
import json
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch
import os
import subprocess
import Inventory26 as inv


def test():
    calls = {}
    def extract(module, *args):
        calls[module] = calls.get(module, 0) + 1
        if module == "TipKit" and calls[module] == 1:
            raise subprocess.TimeoutExpired("extract", 300)
        return [("26.0", "Example", "s:7Example")]
    old = Path.cwd()
    with TemporaryDirectory() as directory:
        try:
            os.chdir(directory)
            sdk, out = Path("iPhoneOS26.5.sdk"), Path(".")
            with patch.object(inv, "GRAPH_MODULES", ["TipKit", "SwiftUI"]), \
                 patch.object(inv, "graph_manifest", return_value={"sdk": "26.5"}) as manifest, \
                 patch.object(inv, "extract_graph", side_effect=extract), \
                 patch.object(inv.subprocess, "run", return_value=subprocess.CompletedProcess("", 0, "", "")):
                first = inv.graphs(sdk, out, set(), {"_$s7ExampleMp"})
                assert calls == {"TipKit": 2, "SwiftUI": 1} and not first["cachedModules"]
                assert (out/"frameworks.tsv").read_text().count("\tcompat\t") == 2
                second = inv.graphs(sdk, out, {"_$s7ExampleMn"}, set())
                assert second["cachedModules"] == ["SwiftUI", "TipKit"]
                assert (out/"frameworks.tsv").read_text().count("\tsystem\t") == 2
                path = Path('build/ios17/sdk-graph-cache/SwiftUI.json')
                data = json.loads(path.read_text())
                assert "compat" not in str(data) and "system" not in str(data)
                assert inv.cached_rows(path, {"sdk": "26.4"}) is None
                path.write_text("incomplete")
                third = inv.graphs(sdk, out, set(), set())
                assert third["cachedModules"] == ["TipKit"] and calls == {"TipKit": 2, "SwiftUI": 2}
                assert (out/"frameworks.tsv").read_text().count("\treview\t") == 2
                manifest.return_value = {"sdk": "26.6"}
                assert inv.graphs(sdk, out, set(), set())["cachedModules"] == []
        finally:
            os.chdir(old)
    print("SDK graph retries, per-build evidence and cache invalidation passed")


if __name__ == "__main__":
    test()
