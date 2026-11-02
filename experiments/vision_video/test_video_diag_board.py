"""Safety gates only; no serial/JTAG/network imports or board access."""
import json
from pathlib import Path
import tempfile
import types
import unittest
from unittest.mock import patch
import video_diag_board_run as board


class Safety(unittest.TestCase):
    def test_phy_and_hdmi_startup_must_be_ready(self):
        def record(status=0x1f,delays=0x01000008,flags=0x10):
            return {'words':{0xa60:status,0xa64:delays,0xc20:flags}}
        self.assertTrue(board.ready_state(record()))
        for bit in range(5):
            self.assertFalse(board.ready_state(record(status=0x1f^(1<<bit))))
        self.assertFalse(board.ready_state(record(delays=8)))
        self.assertFalse(board.ready_state(record(delays=0x01000000)))
        self.assertFalse(board.ready_state(record(flags=0)))
        with self.assertRaisesRegex(RuntimeError,'MDIO'):
            board.ready_state(record(status=0x3f))
        with self.assertRaisesRegex(RuntimeError,'HDMI'):
            board.ready_state(record(flags=0x30))

    def test_frame_zero_requires_independent_local_commit_sequence(self):
        delta={'a00.parser_packets':1317,'a00.parser_pixels':921600,'b00.w0_descriptors':1440}
        before={'words':dict.fromkeys([0xb0c,0xb10,0xa40,0xc0c,0xc20],0)}
        record={'words':{0xa4c:0,0xb0c:1,0xc1c:1,0xc20:0x40}}
        self.assertTrue(board.geometry_ok(delta,record,before))
        for key,value in [(0xc20,0),(0xc1c,0),(0xa4c,1)]:
            changed={'words':dict(record['words'])}
            changed['words'][key]=value
            self.assertFalse(board.geometry_ok(delta,changed,before))
        self.assertFalse(board.geometry_ok(dict(delta,**{'a00.parser_packets':1316}),record,before))

    def test_missing_authorization_stops_before_package_and_runtime(self):
        with patch.object(board,'precheck',side_effect=AssertionError('package accessed')):
            with patch.object(board,'load',side_effect=AssertionError('hardware runtime loaded')):
                with self.assertRaisesRegex(RuntimeError,'authorization required'):
                    board.run(types.SimpleNamespace(authorize_volatile=False,output=None))

    def test_missing_fresh_output_stops_before_runtime(self):
        with patch.object(board,'load',side_effect=AssertionError('hardware runtime loaded')):
            with self.assertRaisesRegex(RuntimeError,'Fresh explicit output'):
                board.run(types.SimpleNamespace(authorize_volatile=True,output=None))

    def test_changed_payload_stops_offline(self):
        with tempfile.TemporaryDirectory() as directory:
            root=Path(directory)
            (root/'fixture.bin').write_bytes(b'changed')
            (root/'PACKAGE.json').write_text(json.dumps(dict(
                status='PASS_OFFLINE_READY_REQUEST_CONFIGURATION',
                files=[dict(path='fixture.bin',sha256='0'*64)],cpu_hz=125000000,npu_hz=50000000)))
            with patch.object(board,'ROOT',root),patch.object(board,'load',side_effect=AssertionError('hardware runtime loaded')):
                with self.assertRaisesRegex(RuntimeError,'Missing/changed file'):
                    board.precheck()


if __name__=='__main__':unittest.main()
