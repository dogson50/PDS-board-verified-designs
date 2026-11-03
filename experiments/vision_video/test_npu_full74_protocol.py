"""Negative transport checks without UART, network, JTAG or FPGA imports."""
import hashlib
import unittest
import zlib

from npu_full74_protocol import check_compute,inspect_camera_compute,load_weights


class Transport(unittest.TestCase):
    def fixture(self):
        data=bytes(range(64))
        manifest=dict(real_weight_transport_bytes=64,weights_sha256=hashlib.sha256(data).hexdigest(),
                      weight_spans=[dict(offset=0x04000000,bytes=64,payload_offset=0,crc32='%08x'%zlib.crc32(data))])
        return manifest,data

    def test_physical_ack_required_and_data_exact(self):
        m,data=self.fixture()
        events=[]
        result=load_weights(m,data,lambda marker,budget:events.append(('receive',marker)),
                            lambda block:events.append(('send',block)) or len(block))
        self.assertEqual([e[0] for e in events],['receive','send','receive'])
        self.assertEqual(events[1][1],data)
        self.assertIn(m['weight_spans'][0]['crc32'].encode(),events[2][1])
        self.assertEqual(result['bytes'],64)

    def test_bad_payload_stops_before_uart(self):
        m,data=self.fixture()
        with self.assertRaisesRegex(RuntimeError,'identity mismatch'):
            load_weights(m,data[:-1],lambda *a:self.fail('UART read'),lambda *a:self.fail('UART write'))

    def test_short_write_not_retried(self):
        m,data=self.fixture()
        writes=[]
        with self.assertRaisesRegex(RuntimeError,'Short UART write'):
            load_weights(m,data,lambda *a:None,lambda block:writes.append(block) or 63)
        self.assertEqual(len(writes),1)

    def test_failed_physical_readback_stops_without_retry(self):
        m,data=self.fixture()
        writes=[]
        def receive(marker,budget):
            if marker.startswith(b'N74_LOADED'):
                raise RuntimeError('injected physical readback CRC mismatch')
        with self.assertRaisesRegex(RuntimeError,'physical readback CRC'):
            load_weights(m,data,receive,lambda block:writes.append(block) or len(block))
        self.assertEqual(len(writes),1)


class ComputeGates(unittest.TestCase):
    def fixture(self):
        expected=dict(positions=8400,pre_nms=0,candidates=0,checksum=607016,kept=0,pairs=0,signature=2166136261)
        m=dict(golden=[dict(op=i,crc32='12345678',products=16) for i in range(74)],macs=1184,
               post_reference=dict(colorbar=expected))
        text=''.join('N74_OP op=%08x cycles=00000001 products=00000010 crc=12345678\r\n'%i for i in range(74))
        fields=[(0x604,'positions'),(0x674,'pre_nms'),(0x678,'candidates'),(0x67c,'checksum'),(0x680,'kept'),(0x69c,'pairs'),(0x6a0,'signature')]
        text+=''.join('N74_POST addr=%08x data=%08x\r\n'%(a,expected[k]) for a,k in fields)
        text+='N74_DONE active_cycles=0000004a elapsed_cycles=00000050 cpu_cycles=00000100 irq_observations=00000049 macs_lo=000004a0 macs_hi=00000000\r\n'
        return m,text

    def test_complete_gate(self):
        m,text=self.fixture()
        self.assertEqual(check_compute(text,m)['numeric_crc_matches'],74)

    def test_changed_operator_crc_rejected(self):
        m,text=self.fixture()
        with self.assertRaisesRegex(RuntimeError,'CRC mismatch'):
            check_compute(text.replace('crc=12345678','crc=12345679',1),m)

    def test_missing_operator_rejected(self):
        m,text=self.fixture()
        with self.assertRaisesRegex(RuntimeError,'Missing/duplicate'):
            check_compute(text[text.index('\n')+1:],m)

    def test_post_checksum_mismatch_rejected(self):
        m,text=self.fixture()
        with self.assertRaisesRegex(RuntimeError,'Post result mismatch'):
            check_compute(text.replace('addr=0000067c data=00094328','addr=0000067c data=00000000'),m)

    def test_live_unchecked_cannot_pass_numeric_camera_mode(self):
        m,text=self.fixture()
        text=text.replace('crc=12345678','crc=unchecked')
        text+='N74_OSD id=00000001 generation=00000001 count=00000000 status=00000000\r\n'
        with self.assertRaisesRegex(RuntimeError,'Missing camera graph'):
            inspect_camera_compute(text,m,1)
        live=inspect_camera_compute(text,m,1,crc_unchecked=True)
        self.assertIsNone(live['operator_crc32'])
        self.assertIsNone(live['numeric_crc_matches'])
        self.assertEqual(live['qualification'],'REAL_EXECUTION_AND_ACK_CRC_UNCHECKED')

    def test_compact_runtime_requires_actual_summary_and_cannot_claim_crc(self):
        m,text=self.fixture()
        text=text[text.index('N74_POST'):]
        text+='N74_GRAPH ops=0000004a crc=unchecked\r\n'
        text+='N74_STAGE prefix_cpu_cycles=00000010 graph_cpu_cycles=00000020 post_cpu_cycles=00000010 osd_cpu_cycles=00000010\r\n'
        text+='N74_OSD id=00000001 generation=00000001 count=00000000 status=00000000\r\n'
        m['compact_runtime']=True
        self.assertIsNone(inspect_camera_compute(text,m,1,crc_unchecked=True)['numeric_crc_matches'])
        with self.assertRaisesRegex(RuntimeError,'execution summary'):
            inspect_camera_compute(text.replace('ops=0000004a','ops=00000049'),m,1,crc_unchecked=True)
        with self.assertRaisesRegex(RuntimeError,'execution summary'):
            inspect_camera_compute(text,m,1)
        changed=text.replace('N74_OSD id=00000001','N74_OSD id=00000002')
        self.assertEqual(inspect_camera_compute(changed,m,2,True,generation=1)['osd']['frame_id'],2)
        with self.assertRaisesRegex(RuntimeError,'stale/invalid ACK'):
            inspect_camera_compute(changed,m,1,True,generation=1)


if __name__=='__main__':
    unittest.main()
