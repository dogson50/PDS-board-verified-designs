"""Offline negative checks from immutable real board snapshots, never opens hardware."""
import copy
import json
from pathlib import Path
import struct
import unittest
import zlib

import video_three_frame as v


class Gates(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        repo = Path(__file__).resolve().parents[2]
        records = v.decoder().parse((repo / 'evidence/C10_RC2_VIDEO_BOARD_20261102/raw/board/combined.uart').read_text('ascii'))
        cls.before, cls.after = records[0], records[2]

    def test_distinct_patterns_and_endianness(self):
        rows = v.input_contract()
        self.assertEqual(len({r['expanded_crc32'] for r in rows}), 3)
        self.assertEqual(rows[0]['expanded_crc32'], '1a0dabc3')
        self.assertEqual(v.frame565(0)[320:322], b'\xff\xff')
        self.assertEqual(v.expanded_words(0)[4*320:4*320+4], b'\x00\x00\xff\x00')

    def test_frame_gate_real_log(self):
        self.assertTrue(v.committed_frame(self.before, self.after, 0, 0, 1))

    def test_network_id_continues_when_bank_wraps(self):
        after = copy.deepcopy(self.after)
        after['words'][0xa4c] = 3
        after['words'][0xc1c] = 4
        self.assertTrue(v.committed_frame(self.before, after, 3, 0, 4))
        with self.assertRaises(ValueError):
            v.committed_frame(self.before, after, 0, 0, 4)

    def test_reject_wrong_identity_or_bank(self):
        for fid, bank, seq in [(1, 0, 1), (0, 1, 1), (0, 0, 0), (0, 0, 2)]:
            with self.assertRaises(ValueError):
                v.committed_frame(self.before, self.after, fid, bank, seq)

    def test_reject_missing_or_bad_packet_commit_response(self):
        for address in [0xa40, 0xa44, 0xa0c, 0xb0c, 0xb18, 0xb1c, 0xb20, 0xb24, 0xb28]:
            bad = copy.deepcopy(self.after)
            bad['words'][address] += 1
            with self.subTest(address=address), self.assertRaises(ValueError):
                v.committed_frame(self.before, bad, 0, 0, 1)

    def test_counter_reset_and_saturation_rejected(self):
        for value in [0, 0xffffffff]:
            bad = copy.deepcopy(self.after)
            bad['words'][0xc0c] = value
            with self.assertRaises(ValueError):
                v.committed_frame(self.before, bad, 0, 0, 1)

    def test_stable_r0_interval(self):
        after = copy.deepcopy(self.after)
        after['generation'] += 1
        after['words'][0xc0c] += v.PIXELS
        after['words'][0xc10] += 1
        self.assertTrue(v.stable_display(self.after, after, 1))
        for address in [0xc1c, 0xb0c, 0xb18]:
            bad = copy.deepcopy(after)
            bad['words'][address] += 1
            with self.assertRaises(ValueError):
                v.stable_display(self.after, bad, 1)

    def test_saturated_total_proves_only_a_lower_bound(self):
        after = copy.deepcopy(self.after)
        after['generation'] += 1
        after['words'][0xc0c] = 0xffffffff
        after['words'][0xc10] += 100
        with self.assertRaises(ValueError):
            v.stable_display(self.after, after, 1)
        result = v.stable_display(self.after, after, 1, allow_saturated_r0=True)
        self.assertEqual(result['saturated_counter_lower_bounds']['c00.r0_take'], 0xffffffff-self.after['words'][0xc0c])
        before = copy.deepcopy(self.after)
        before['words'][0xc0c] = 0xffffffff
        with self.assertRaises(ValueError):
            v.stable_display(before, after, 1, allow_saturated_r0=True)
        result = v.stable_display(before, after, 1, allow_saturated_r0=True, allow_unmeasured=True)
        self.assertEqual(result['display_qualification'], 'SATURATED_PIXEL_COUNTER_NO_FULL_R0_INTERVAL_CLAIM')
        after['words'][0xb24] = 1
        with self.assertRaises(ValueError):
            v.stable_display(before, after, 1, allow_saturated_r0=True, allow_unmeasured=True)


if __name__ == '__main__':
    unittest.main(verbosity=2)
