"""Check independent cache event/AXI accounting in a completed simulation."""
import re
import sys
from pathlib import Path


def check(path):
    text = Path(path).read_text()
    profiles = {}
    for scope, cache, fields in re.findall(
            r"^(CACHE_(?:WORKLOAD_)?PROFILE) cache=([ID]) (.*)$", text, re.M):
        values = {k: int(v) for k, v in re.findall(r"(\w+)=(\d+)", fields)}
        assert values["access"] == values["hit"] + values["miss"], (scope, cache, values)
        profiles[scope, cache] = values
    for cache in "ID":
        total = profiles["CACHE_PROFILE", cache]
        assert total["refill"] == total["read_bursts"] == total["miss"], total
        assert total["read_beats"] == 8 * total["read_bursts"], total
        assert total["writeback"] == total["write_bursts"], total
        assert total["write_beats"] == 8 * total["write_bursts"], total
        window = profiles["CACHE_WORKLOAD_PROFILE", cache]
        assert window["cycles"] > 0 and window["access"] > 0, window
        for field in window:
            assert window[field] <= total[field], (field, window, total)
    assert "CACHE_WORKLOAD_PROFILE_MISSING" not in text
    print("CACHE_PROFILE_ACCOUNTING_PASS", path)


if __name__ == "__main__":
    for log in sys.argv[1:]:
        check(log)
