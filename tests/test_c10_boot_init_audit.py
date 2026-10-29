"""Replicated address flops require exact sequential driver identity."""
import sys
from pathlib import Path
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from audit_c10_boot_init import address_binding, flop_signatures


class BootAddressBindingTest(unittest.TestCase):
    def setUp(self):
        self.expression = "{1'b1, " + ', '.join(f'addr[{i}]' for i in range(13, -1, -1)) + ", 1'b1}"
        self.original = """GTP_DFF_CE #(.GRS_EN("TRUE"), .INIT(1'b0)) original (
            .Q (addr[0]), .D (data0), .CLK (clk), .C (reset), .CE (enable));"""
        self.replica = self.original.replace('original', 'copy').replace('addr[0]', 'replica0')

    def test_ordered_bus(self):
        self.assertTrue(address_binding(self.expression, 'addr', {})['valid'])
        self.assertFalse(address_binding(self.expression.replace('addr[5]', 'addr[6]'), 'addr', {})['valid'])
        self.assertFalse(address_binding(self.expression.replace("{1'b1", "{1'b0"), 'addr', {})['valid'])

    def test_verified_replica(self):
        proof = address_binding(self.expression.replace('addr[0]', 'replica0'), 'addr',
                                flop_signatures(self.original + self.replica))
        self.assertTrue(proof['valid'])
        self.assertEqual(len(proof['replicated_flops']), 1)

    def test_mismatched_replica_rejected(self):
        for old, new in [('data0', 'data1'), ('clk', 'clk2'), ('reset', 'reset2'),
                         ('enable', 'enable2'), ("1'b0", "1'b1"), ('TRUE', 'FALSE')]:
            with self.subTest(pin=old):
                signatures = flop_signatures(self.original + self.replica.replace(old, new))
                self.assertFalse(address_binding(self.expression.replace('addr[0]', 'replica0'),
                                                 'addr', signatures)['valid'])
        self.assertFalse(address_binding(self.expression.replace('addr[0]', 'replica0'), 'addr', {})['valid'])


if __name__ == '__main__':
    unittest.main()
