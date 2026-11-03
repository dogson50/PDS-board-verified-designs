"""Transport/protocol tests only: no USB, UART, network, FPGA or inference."""
import json
from pathlib import Path
import sys
import tempfile
import threading
import time
import unittest
from unittest.mock import patch

from host import InferenceJournal, VideoProducer, run_stream


class Source:
    def __init__(self):
        self.lock = threading.Lock()
        self.error = None
        self.latest = (time.monotonic(), time.time(), b'12345678', 1)


class HostTest(unittest.TestCase):
    def test_first_firmware_failure_retains_partial_transport_metrics(self):
        class Producer:
            error = None
            def __init__(self, *args): pass
            def lookup(self, network): return {}
            def close(self): pass
            def metrics(self): return dict(sent_frames=8, skipped_usb_samples=1)
        class Port:
            in_waiting = 1
            def read(self, size): return b'RC2_VIDEO_DIAG_FAIL code=00007953\r\n'
            def write(self, data): pass
        with tempfile.TemporaryDirectory() as tmp, patch('host.VideoProducer', Producer):
            with self.assertRaisesRegex(RuntimeError, '00007953'):
                run_stream(Port(), None, None, [], Path(tmp), 30)
            metrics = json.loads((Path(tmp) / 'METRICS.json').read_text())
            self.assertEqual(metrics['status'], 'FAILED_PARTIAL')
            self.assertEqual(metrics['sent_frames'], 8)
            self.assertEqual(metrics['inferences'], 0)
            self.assertIsNone(metrics['hdmi_input_update_fps'])

    def test_video_progresses_without_inference_feedback(self):
        with tempfile.TemporaryDirectory() as tmp:
            output = Path(tmp)
            source = Source()
            # A native-transport stand-in returns only after each complete input.
            command = [sys.executable, '-u', '-c',
                       'import sys,time\n'
                       'i=0\n'
                       'while True:\n'
                       ' p=sys.stdin.buffer.read(8)\n'
                       ' if len(p)!=8: break\n'
                       ' time.sleep(.01)\n'
                       ' print("ASYNC_SENT frame=%d"%i,flush=True)\n'
                       ' i+=1\n']
            producer = VideoProducer(source, lambda pixels: pixels, command, output, fps=100)
            try:
                for seq in range(2, 101):
                    with source.lock:
                        source.latest = (time.monotonic(), time.time(), b'12345678', seq)
                    time.sleep(.002)
                deadline = time.monotonic() + 3
                while producer.sent < 5 and not producer.error and time.monotonic() < deadline:
                    time.sleep(.01)
                self.assertIsNone(producer.error)
                self.assertGreaterEqual(producer.sent, 5)
                self.assertGreater(producer.skipped_usb, 0)
            finally:
                producer.close()
            rows = [json.loads(line) for line in (output / 'inputs.jsonl').read_text().splitlines()]
            self.assertEqual([row['network_id'] for row in rows], list(range(len(rows))))
            self.assertTrue(all(len(row['payload_sha256']) == 64 for row in rows))
            self.assertTrue(all(a['usb_sequence'] < b['usb_sequence'] for a, b in zip(rows, rows[1:])))
            print('ASYNC_HOST_VIDEO_PASS sent=%d skipped_usb=%d inference_feedback=0 synthetic_transport=1' %
                  (len(rows), producer.skipped_usb))

    def test_metadata_latency_and_first_firmware_error(self):
        with tempfile.TemporaryDirectory() as tmp:
            journal = InferenceJournal(lambda network: dict(capture_monotonic=10 + network),
                                       Path(tmp) / 'inferences.jsonl')
            try:
                for generation, (network, source) in enumerate([(0, 1), (3, 3)], 1):
                    journal.line('N74_SOURCE id=%08x network=%08x stamp_ms=000003e8 bank=01000000' %
                                 (source, network))
                    journal.line('N74_RX raw_bad=%08x staged_bad=00000000 filtered=%08x post_good=%08x clean_commit=%08x sample=pre_osd' %
                                 (generation * 2, generation, generation * 1000, source))
                    journal.line('N74_DETECTION index=00000000 word=00000010 word=00000096 '
                                 'word=00000050 word=000000c8 word=00079c40 word=00000000')
                    journal.line('N74_VIDEO stamp_ms=%08x sequence=%08x scans=%08x updates=%08x' %
                                 (1900 + 1000 * network, 9 + network, 60 + 60 * network, 10 + 10 * network))
                    journal.line('N74_OSD id=%08x generation=%08x count=00000001 status=00000000' %
                                 (source, generation), received=10.9 + network)
                    journal.line('N74_GRAPH ops=0000004a crc=unchecked')
                    journal.line('N74_STAGE prefix_cpu_cycles=0000007d graph_cpu_cycles=000000fa post_cpu_cycles=00000000 osd_cpu_cycles=0000007d')
                    journal.line('N74_DONE active_cycles=00000064 elapsed_cycles=000000c8 cpu_cycles=000001f4')
                self.assertAlmostEqual(journal.metrics()['inference_fps'], 1 / 3)
                self.assertAlmostEqual(journal.metrics()['capture_to_ack_mean_seconds'], .9)
                self.assertFalse(journal.metrics()['face_qualified'])
                self.assertEqual(journal.metrics()['hdmi_scan_fps'], 60)
                self.assertEqual(journal.metrics()['hdmi_input_update_fps'], 10)
                self.assertEqual(journal.metrics()['uncommitted_inputs_between_npu_sources'], 1)
                self.assertEqual(journal.metrics()['npu_skipped_committed_frames'], 1)
                self.assertAlmostEqual(journal.metrics()['stage_mean_seconds']['prefix_cpu_cycles'],.000001)
                self.assertEqual(journal.metrics()['rx_observation_deltas'],
                                 dict(raw_bad=2, staged_bad=0, filtered=1, post_good=1000, clean_commit=2))
                with self.assertRaisesRegex(RuntimeError, 'DIAG_FAIL'):
                    journal.line('DIAG_FAIL code=00007400')
            finally:
                journal.close()
            rows = [json.loads(line) for line in (Path(tmp) / 'inferences.jsonl').read_text().splitlines()]
            self.assertEqual(rows[0]['boxes'][0]['class_id'], 7)
            self.assertEqual(rows[0]['boxes'][0]['confidence'], 40000)
            self.assertEqual(rows[0]['graph_ops'],74)

    def test_until_stop_fault_holds_and_stops_input_once(self):
        class Producer:
            error=None
            closed=0
            def __init__(self,*args): pass
            def lookup(self,network): return {}
            def close(self): self.closed+=1
            def metrics(self): return dict(sent_frames=8,skipped_usb_samples=1)
        with tempfile.TemporaryDirectory() as tmp,patch('host.VideoProducer',Producer):
            output=Path(tmp)
            class Port:
                in_waiting=1
                reads=0
                writes=[]
                def write(self,data): self.writes.append(data)
                def read(self,size):
                    self.reads+=1
                    if self.reads==1:return b'RC2_VIDEO_DIAG_FAIL code=00007953\r\n'
                    self.assert_hold=json.loads((output/'METRICS.json').read_text())['status']=='FAULT_HOLD'
                    (output/'STOP').touch()
                    return b''
            port=Port()
            metrics=run_stream(port,None,None,[],output,None)
            self.assertTrue(port.assert_hold)
            self.assertEqual(metrics['status'],'FAILED_PARTIAL')
            self.assertEqual(port.reads,2)
            self.assertEqual(port.writes,[b's',b's'])

    def test_recovery_ack_uses_existing_network_window(self):
        class Producer:
            error=None
            def __init__(self,*args): pass
            def lookup(self,network): return {}
            def close(self): pass
            def metrics(self): return dict(sent_frames=8,skipped_usb_samples=1)
        with tempfile.TemporaryDirectory() as tmp,patch('host.VideoProducer',Producer):
            output=Path(tmp)
            class Port:
                in_waiting=1
                reads=0
                writes=[]
                def write(self,data): self.writes.append(data)
                def read(self,size):
                    self.reads+=1
                    if self.reads>3:
                        (output/'STOP').touch()
                        return b''
                    return ('N74_RECOVERABLE_PACKET_DROP raw_only=00000000 staged_only=00000000 both=00000001 packets=00000001 aborted_frames=00000001 network=%08x clean_commit=00000000\r\n'%self.reads).encode()
            port=Port()
            metrics=run_stream(port,None,None,[],output,None)
            self.assertEqual(port.writes[:3],[b'c',b'c',b's'])
            self.assertEqual(metrics['recoverable_aborted_frames'],2)
            self.assertIn('Consecutive',metrics['error'])

    def test_15min_checkpoint_keeps_service_running_and_changes_only_input_rate(self):
        clock=[0]
        instances=[]
        class Producer:
            error=None
            sent=18000
            def __init__(self,*args):
                self.fps=args[-1]
                instances.append(self)
            def lookup(self,network): return {}
            def close(self): pass
            def metrics(self): return dict(sent_frames=self.sent,skipped_usb_samples=0)
        class Journal:
            count=1000
            def __init__(self,*args): pass
            @property
            def last_ack(self): return clock[0]
            def close(self): pass
            def metrics(self): return dict(inferences=self.count)
        with tempfile.TemporaryDirectory() as tmp,patch('host.VideoProducer',Producer),\
                patch('host.InferenceJournal',Journal),patch('host.time.monotonic',lambda:clock[0]):
            output=Path(tmp)
            class Port:
                in_waiting=1
                reads=0
                def write(self,data): pass
                def read(self,size):
                    self.reads+=1
                    if self.reads==1:clock[0]=900
                    else:
                        self.running=json.loads((output/'METRICS.json').read_text())
                        clock[0]=910
                        (output/'STOP').touch()
                    return b''
            port=Port()
            metrics=run_stream(port,None,None,[],output,None,20)
            self.assertEqual(port.reads,2)
            self.assertEqual(port.running['status'],'RUNNING')
            self.assertTrue(port.running['checkpoint_15min'])
            self.assertEqual(instances[0].fps,30)
            self.assertEqual(metrics['status'],'STOPPED')
            self.assertEqual(metrics['rate_change']['inferences'],1000)


if __name__ == '__main__':
    unittest.main()
