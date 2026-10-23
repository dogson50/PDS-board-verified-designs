"""Hardware-free checks of the volatile-board admission boundaries."""
import contextlib
import importlib.util
import io
import json
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch


HOST = Path(__file__).resolve().parents[1] / "host/run_soc_bringup.py"
SPEC = importlib.util.spec_from_file_location("soc_bringup", HOST)
BOARD = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(BOARD)


class BoardAdmissionTests(unittest.TestCase):
    def test_uart_report_marker_accepts_text_and_preserves_raw_evidence(self):
        payload = b"CM_OS_BOTH_PASS\r\nCM_OS_REPORT_END\r\n"
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "coremark.uart"
            port = SimpleNamespace(in_waiting=len(payload), read=lambda size: payload)
            for marker in ("CM_OS_REPORT_END", b"CM_OS_REPORT_END"):
                text = BOARD.capture_uart(port, path, 1, marker)
                self.assertIn("CM_OS_BOTH_PASS", text)
                self.assertEqual(path.read_bytes(), payload)

    def test_unreviewed_timing_never_opens_board(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "build.json").write_text(json.dumps({"timing_status": "PASS",
                "rtl_sim_status": "PASS", "timing_coverage_status": "PENDING_REVIEW"}))
            command = [str(HOST), str(root / "loader.bin"), "--selected-build",
                       str(root / "build.json"), "--bitstream", str(root / "candidate.sbit"),
                       "--output", str(root / "out")]
            with patch.object(sys, "argv", command), patch.object(BOARD, "volatile_program") as program, \
                    contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(BOARD.main(), 1)
            result = json.loads((root / "out/RESULT.json").read_text())
            self.assertFalse(result["shared_lock_acquired"])
            self.assertFalse(result["board_programmed"])
            self.assertIn("coverage", result["error"])
            program.assert_not_called()

    def configure_fixture(self, root):
        for name in ("cdt_cfg_shell.exe", "cdt_js.exe"):
            (root / name).touch()
        return {"board_programmed": False, "done_bit_1": False}

    def configuration_responses(self, outputs):
        responses = iter(outputs)

        def run(*args, **kwargs):
            kwargs["stdout"].write(next(responses))
            return SimpleNamespace(returncode=0)
        return run

    def test_unexpected_chain_stops_before_programming(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            result = self.configure_fixture(root)
            with patch.object(BOARD, "config_server_ready", return_value=True), \
                    patch.object(BOARD.subprocess, "run", side_effect=self.configuration_responses(
                        [b"PG2L200H\nPG2L50H\nV06_SCAN_DONE\n"])) as run:
                with self.assertRaisesRegex(RuntimeError, "Unexpected JTAG chain"):
                    BOARD.volatile_program(root / "candidate.sbit", root, root, result)
            self.assertEqual(run.call_count, 1)
            self.assertFalse(result["board_programmed"])
            self.assertFalse((root / "program.tcl").exists())

    def test_command_success_without_done_is_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            result = self.configure_fixture(root)
            outputs = [b"PG2L200H\nV06_SCAN_DONE\n",
                       b"The done bit is 1\nV06_PROGRAM_DONE\n",
                       b"PG2L200H\nThis device configure situation (done bit): 0\nV06_POST_PROGRAM_SCAN_DONE\n"]
            with patch.object(BOARD, "config_server_ready", return_value=True), \
                    patch.object(BOARD.subprocess, "run", side_effect=self.configuration_responses(outputs)):
                with self.assertRaisesRegex(RuntimeError, "DONE was not asserted"):
                    BOARD.volatile_program(root / "candidate.sbit", root, root, result)
            self.assertFalse(result["board_programmed"])


if __name__ == "__main__":
    unittest.main()
