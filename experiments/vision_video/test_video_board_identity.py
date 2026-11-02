"""Offline identity oracle regression using immutable board and prior RTL logs."""
import copy
import importlib.util
from pathlib import Path
import unittest

HERE = Path(__file__).resolve().parent
BASE = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1')


def load(name):
    spec = importlib.util.spec_from_file_location(name, HERE / (name + '.py'))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


decoder = load('video_diag_decode')
runner = load('video_diag_board_run')


class FrameIdentity(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        records = decoder.parse((BASE / 'board_diag_20261102_r1/board_result/combined.uart').read_text(encoding='ascii'))
        cls.before, cls.after = records[0], records[2]
        cls.delta = decoder.compare(cls.before, cls.after)['counter_delta']

    def test_actual_board_independent_ids(self):
        self.assertEqual(self.after['words'][0xa4c], 0)
        self.assertEqual(self.after['words'][0xc1c], 1)
        self.assertTrue(runner.geometry_ok(self.delta, self.after, self.before))

    def test_wrong_wire_id_rejected(self):
        after = copy.deepcopy(self.after)
        after['words'][0xa4c] = 1
        self.assertFalse(runner.geometry_ok(self.delta, after, self.before))

    def test_stale_or_future_descriptor_rejected(self):
        for value in [0, 2, 0xffffffff]:
            with self.subTest(sequence=value):
                after = copy.deepcopy(self.after)
                after['words'][0xc1c] = value
                self.assertFalse(runner.geometry_ok(self.delta, after, self.before))

    def test_unseen_descriptor_rejected(self):
        after = copy.deepcopy(self.after)
        after['words'][0xc20] &= ~0x40
        self.assertFalse(runner.geometry_ok(self.delta, after, self.before))

    def test_nonfresh_baseline_rejected(self):
        for address, value in [(0xb0c, 1), (0xb10, 1), (0xa40, 1), (0xc0c, 1), (0xc20, 0x40)]:
            with self.subTest(address=address):
                before = copy.deepcopy(self.before)
                before['words'][address] = value
                self.assertFalse(runner.geometry_ok(self.delta, self.after, before))

    def test_missing_packet_pixel_or_block_rejected(self):
        for key in ['a00.parser_packets', 'a00.parser_pixels', 'b00.w0_descriptors']:
            with self.subTest(counter=key):
                delta = dict(self.delta)
                delta[key] -= 1
                self.assertFalse(runner.geometry_ok(delta, self.after, self.before))

    def test_previous_independent_rtl_twoframe_contract(self):
        records = decoder.parse((BASE / 'video_diag_r10/snapshots_uart.txt').read_text(encoding='ascii'))
        # Existing RTL test uses network IDs 1 then 8; local descriptors are 1,2.
        self.assertEqual((records[0]['words'][0xa4c], records[0]['words'][0xc1c]), (1, 1))
        self.assertEqual((records[1]['words'][0xa4c], records[1]['words'][0xc1c]), (8, 2))


if __name__ == '__main__':
    unittest.main(verbosity=2)
