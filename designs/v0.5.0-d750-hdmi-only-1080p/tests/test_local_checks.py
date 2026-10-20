"""Safety gates can be tested without PDS, JTAG, a camera, or a display."""
from pathlib import Path
import json
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'host'))
import run_local


class LocalChecks(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        (self.root/'evidence').mkdir()
        (self.root/'artifacts').mkdir()
        self.bit = self.root/'artifacts/hdmi_in2out_top.sbit'
        self.bit.write_bytes(b'frozen bit')
        self.source = self.root/'top.sv'
        self.source.write_bytes(b'module top; endmodule\n')
        (self.root/'evidence/BUILD_SUMMARY.json').write_text(json.dumps(dict(
            firmware_id='D7500003', timing_status='PASS', bit_sha256=run_local.sha(self.bit))))
        (self.root/'SOURCE_HASHES.json').write_text(json.dumps({'top.sv':run_local.sha(self.source)}))
        self.root_patch = patch.object(run_local, 'ROOT', self.root)
        self.disk_patch = patch.object(run_local.shutil, 'disk_usage', return_value=type('Disk', (), {'free':20*1024**3})())
        self.root_patch.start();self.disk_patch.start()

    def tearDown(self):
        self.disk_patch.stop();self.root_patch.stop();self.temp.cleanup()

    def test_valid_release(self):
        self.assertEqual(run_local.check_release()[0], self.bit)

    def test_wrong_bit_rejected(self):
        self.bit.write_bytes(b'wrong bit')
        with self.assertRaisesRegex(RuntimeError, 'bit SHA256'): run_local.check_release()

    def test_modified_source_rejected(self):
        self.source.write_bytes(b'wrong source')
        with self.assertRaisesRegex(RuntimeError, 'source changed'): run_local.check_release()

    def test_primary_only_fullscreen_rejected(self):
        primary=dict(source_name='DISPLAY1',monitor_name='PDS1080P',desktop_position=(0,0),
                     signal=dict(active=(1920,1080),pixel_rate=148500000))
        with patch.object(run_local,'query',return_value={'paths':[primary]}):
            with self.assertRaisesRegex(RuntimeError,'separate primary'):
                run_local.display_target(dict(display=None,monitor_name='PDS1080P'))

    def test_actual_4k_signal_rejected(self):
        target=dict(source_name='DISPLAY2',monitor_name='PDS1080P',desktop_position=(2560,0),
                    signal=dict(active=(3840,2160),pixel_rate=297000000))
        with patch.object(run_local,'query',return_value={'paths':[target,{'source_name':'DISPLAY1'}]}):
            with self.assertRaisesRegex(RuntimeError,'ACTIVE HDMI signal'):
                run_local.display_target(dict(display='DISPLAY2',monitor_name='PDS1080P'))


if __name__=='__main__': unittest.main()
