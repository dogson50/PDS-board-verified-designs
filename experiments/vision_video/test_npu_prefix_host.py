"""Regression for a failed NIC query after SRAM configuration; no hardware imports."""
import argparse
from contextlib import redirect_stdout
import io
import json
from pathlib import Path
import subprocess
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

import npu_prefix_board_run as runner


class HostPreflight(unittest.TestCase):
    def test_no_permission_rejected_before_precheck(self):
        args = argparse.Namespace(authorize_prefix=False, output=None)
        with patch.object(runner, 'precheck', side_effect=AssertionError('precheck entered')):
            with self.assertRaisesRegex(RuntimeError, 'authorization required'):
                runner.run(args)

    def test_nic_timeout_precedes_hardware_import_and_no_retry(self):
        calls = []

        def check(*args):
            calls.append('network')
            raise subprocess.TimeoutExpired(['powershell.exe','Get-NetIPAddress'],30)

        def load(name, path):
            self.assertEqual(name, 'prefix_link', 'Hardware imported before NIC validation')
            return SimpleNamespace(require_board_link=check)

        manifest = dict(qualified_runtime={}, native_sender_sha256='same',
                        board_link_sha256='same', firmware_sha256='firmware')
        with tempfile.TemporaryDirectory() as folder:
            out = Path(folder)/'result'
            args = argparse.Namespace(authorize_prefix=True, output=out, pds_bin=Path('unused'))
            with patch.object(runner,'precheck',return_value=manifest), \
                 patch.object(runner,'sha',return_value='same'), \
                 patch.object(runner,'load',side_effect=load), redirect_stdout(io.StringIO()):
                self.assertEqual(runner.run(args),1)
            row = json.loads((out/'RESULT.json').read_text('utf-8'))
            self.assertEqual(calls,['network'])
            self.assertFalse(row['shared_lock_acquired'])
            self.assertFalse(row['board_programmed'])
            self.assertEqual(row['submitted_frames'],0)
            self.assertNotIn('npu_start_requested',row)
            self.assertFalse(row['automatic_retry'])
            self.assertIn('TimeoutExpired',row['error'])
            self.assertEqual((out/'combined.uart').read_bytes(),b'')


if __name__ == '__main__':
    unittest.main()
