"""Reject missing/changed actual CPU records and stale display ACK without I/O."""
import unittest

from npu_full74_protocol import check_target_osd,inspect_camera_compute
from test_npu_full74_protocol import ComputeGates,Transport


class TargetOSD(unittest.TestCase):
    def fixture(self):
        post=dict(kept=1,detections=[dict(x1=10,y1=150,x2=100,y2=300,score=30000,cls=5,anchor=200)])
        text='N74_DETECTION index=00000000 word=0000000a word=00000096 word=00000064 word=0000012c word=00057530 word=000000c8\r\n'
        text+='N74_OSD id=00000001 generation=00000001 count=00000001 status=00000000\r\n'
        return post,text

    def test_exact_actual_records_and_ack(self):
        post,text=self.fixture()
        self.assertEqual(check_target_osd(text,post)['count'],1)

    def test_missing_and_duplicate_records(self):
        post,text=self.fixture()
        with self.assertRaises(RuntimeError):check_target_osd(text[text.index('\n')+1:],post)
        with self.assertRaises(RuntimeError):check_target_osd(text+text,post)

    def test_each_record_word_is_checked(self):
        post,text=self.fixture()
        for word in ['0000000a','00000096','00000064','0000012c','00057530','000000c8']:
            with self.subTest(word=word),self.assertRaisesRegex(RuntimeError,'record mismatch'):
                check_target_osd(text.replace('word='+word,'word=00000000'),post)

    def test_wrong_frame_generation_count_status_rejected(self):
        post,text=self.fixture()
        for key in ['id','generation','count','status']:
            value='00000001' if key!='status' else '00000000'
            with self.subTest(key=key),self.assertRaisesRegex(RuntimeError,'ack mismatch'):
                check_target_osd(text.replace(key+'='+value,key+'=00000002'),post)

    def test_zero_detections_cannot_claim_nonzero(self):
        _,text=self.fixture()
        with self.assertRaises(RuntimeError):check_target_osd(text,dict(kept=0,detections=[]))

    def test_second_frame_rejects_stale_first_ack(self):
        post,text=self.fixture()
        with self.assertRaisesRegex(RuntimeError,'ack mismatch'):
            check_target_osd(text,post,2,2)
        second=text.replace('id=00000001 generation=00000001','id=00000002 generation=00000002')
        self.assertEqual(check_target_osd(second,post,2,2)['frame_id'],2)

    def test_camera_zero_frame_requires_fresh_ack_and_pending_numeric(self):
        manifest,text=ComputeGates().fixture()
        text+='N74_OSD id=00000002 generation=00000002 count=00000000 status=00000000\r\n'
        result=inspect_camera_compute(text,manifest,2)
        self.assertIsNone(result['numeric_crc_matches'])
        self.assertEqual(result['post']['kept'],0)
        with self.assertRaisesRegex(RuntimeError,'stale/invalid'):
            inspect_camera_compute(text.replace('generation=00000002','generation=00000001'),manifest,2)

    def test_camera_actual_records_are_preserved_without_claiming_golden(self):
        manifest,text=ComputeGates().fixture()
        _,detection=TargetOSD().fixture()
        text=text.replace('addr=00000680 data=00000000','addr=00000680 data=00000001')+detection
        result=inspect_camera_compute(text,manifest,1)
        self.assertEqual(result['post']['detections'][0]['x1'],10)
        self.assertIsNone(result['numeric_crc_matches'])
        with self.assertRaisesRegex(RuntimeError,'record invalid'):
            inspect_camera_compute(text.replace('word=00000064','word=00000001'),manifest,1)


if __name__=='__main__':
    unittest.main()
