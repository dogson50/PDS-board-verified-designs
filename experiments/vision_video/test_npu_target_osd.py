"""Reject missing/changed actual CPU records and stale display ACK without I/O."""
import unittest

from npu_full74_protocol import check_target_osd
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


if __name__=='__main__':
    unittest.main()
