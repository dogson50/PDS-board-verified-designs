"""Preserve distinct setup and reset failures sharing the same clock pair."""
import importlib.util
import unittest
from pathlib import Path


SPEC = importlib.util.spec_from_file_location(
    "sta_summary", Path(__file__).resolve().parents[1] / "tools/summarize_pds_sta.py")
STA = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(STA)


class SummaryTests(unittest.TestCase):
    def test_recovery_is_not_hidden_by_worse_setup(self):
        blocks = []
        for check, slack in (("Setup", -0.817), ("Recovery", -0.484), ("Setup", -0.100)):
            blocks.extend(["Startpoint  : launch/CLK", "Endpoint    : capture/D",
                           "Path Type   : max (slow corner)",
                           " Clock cpu (rising edge)", " Clock cpu (rising edge)",
                           f" {check} time -0.1 1.0", f" Slack (VIOLATED) {slack:.3f}"])
        result = STA.summarize_lines(blocks)
        paths = {entry["check"]: entry for entry in result["worst_reported_paths"]}
        self.assertEqual(set(paths), {"Setup", "Recovery"})
        self.assertEqual(paths["Setup"]["slack_ns"], -0.817)
        self.assertEqual(paths["Recovery"]["slack_ns"], -0.484)


if __name__ == "__main__":
    unittest.main()
