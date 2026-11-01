"""Offline safety tests; hardware entry points are mocked and never invoked."""
import argparse
import ast
from datetime import datetime, timedelta
import functools
import importlib.util
import json
from pathlib import Path
import socket
import subprocess
import tempfile
import time
import unittest
from unittest.mock import patch


ROOT = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location('handoff', ROOT / 'board_handoff.py')
h = importlib.util.module_from_spec(spec)
spec.loader.exec_module(h)


class OfflineSafety(unittest.TestCase):
    def args(self, action, **kw):
        values = dict(action=action, onsite_confirmed=False, authorize_v1_sram=False,
                      authorize_rc2_sram=False, authorize_v1_rollback=False, v1_result=None)
        values.update(kw)
        return argparse.Namespace(**values)

    def test_package_precheck_cannot_connect_or_run_a_process(self):
        with patch.object(socket, 'create_connection', side_effect=AssertionError('socket access')), \
                patch.object(subprocess, 'run', side_effect=AssertionError('process execution')), \
                patch.object(subprocess, 'Popen', side_effect=AssertionError('process creation')), \
                patch.object(h, 'load_runtime', side_effect=AssertionError('hardware import')):
            result = h.precheck()
        self.assertEqual(result['status'], 'PASS_OFFLINE_PACKAGE_ONLY_NO_BOARD_IO')
        self.assertFalse(result['hardware_accessed'])

    def test_all_board_actions_reject_missing_onsite_confirmation(self):
        for action in ['v1-health', 'rc2-smoke', 'rollback-v1']:
            with self.subTest(action=action), self.assertRaisesRegex(RuntimeError, 'onsite'):
                h.validate_stage(self.args(action))

    def test_rc2_requires_its_own_authorization(self):
        with self.assertRaisesRegex(RuntimeError, 'separate RC2'):
            h.validate_stage(self.args('rc2-smoke', onsite_confirmed=True, authorize_v1_sram=True))

    def test_rollback_never_implicit(self):
        with self.assertRaisesRegex(RuntimeError, 'rollback authorization'):
            h.validate_stage(self.args('rollback-v1', onsite_confirmed=True, authorize_rc2_sram=True))

    def test_rc2_rejects_failed_and_historical_v1(self):
        for value in [dict(status='FAIL_STOP_NO_RETRY'), dict(
            status='UART_BRINGUP_PASS_NOT_COMPLETE_SOC_ACCEPTANCE', bit_sha256=h.V1_SHA,
            done_bit_1=True, shared_lock_released=True, board_programmed=True,
            scanned_pango_devices=['PG2L200H'],
            updated_at=(datetime.now().astimezone()-timedelta(days=1)).isoformat(),
            tests={n: dict(status='PASS') for n in ['sram_loader', 'ddr_stress', 'cpu_clock']})]:
            with tempfile.TemporaryDirectory() as folder:
                result = Path(folder) / 'RESULT.json'
                result.write_text(json.dumps(value), encoding='utf-8')
                with self.assertRaises(RuntimeError):
                    h.validate_stage(self.args('rc2-smoke', onsite_confirmed=True,
                        authorize_rc2_sram=True, v1_result=result))

    def test_early_missing_flags_cannot_reach_runtime(self):
        with patch.object(h, 'load_runtime', side_effect=AssertionError('hardware import')):
            with self.assertRaisesRegex(RuntimeError, 'onsite'):
                h.main(['v1-health'])

    def test_original_uart_nak_stops_after_one_write(self):
        # Compile only the pure transaction helper, without importing serial or its CLI.
        tree = ast.parse((ROOT / 'tools/uart_download.py').read_text(encoding='utf-8-sig'))
        function = next(n for n in tree.body if isinstance(n, ast.FunctionDef) and n.name == 'transact')
        namespace = dict(time=time, ACK=0x79)
        exec(compile(ast.Module(body=[function], type_ignores=[]), '<transaction-only>', 'exec'), namespace)
        class Port:
            writes = 0
            def reset_input_buffer(self): pass
            def write(self, packet): self.writes += 1
            def flush(self): pass
            def read(self, count): return b'\x1f'
        port = Port()
        with self.assertRaisesRegex(RuntimeError, 'target returned'):
            functools.partial(namespace['transact'], retries=1)(port, b'packet', 'test')
        self.assertEqual(port.writes, 1)


if __name__ == '__main__':
    unittest.main(verbosity=2)
