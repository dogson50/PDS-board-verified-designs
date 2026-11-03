"""Async runtime components, called inside the existing exclusive board session.

This module never acquires a device, programs a board or runs a detector.
"""
from collections import OrderedDict, deque
import hashlib
import json
from pathlib import Path
import re
import subprocess
import threading
import time

from npu_camera_live_control import InputFaultWindow


class VideoProducer:
    """One latest camera sample and one native frame in flight, independent of UART."""

    def __init__(self, source, convert, sender, output, fps=10):
        self.source, self.convert = source, convert
        self.output, self.fps = Path(output), fps
        self.stop = threading.Event()
        self.lock = threading.Lock()
        self.inputs = OrderedDict()
        self.sent = self.skipped_usb = 0
        self.first_completed = self.last_completed = None
        self.error = None
        self.stderr = (self.output / 'sender.stderr').open('xb')
        self.process = subprocess.Popen(sender, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                        stderr=self.stderr,
                                        creationflags=getattr(subprocess, 'CREATE_NO_WINDOW', 0))
        self.thread = threading.Thread(target=self._produce, daemon=True)
        self.thread.start()

    def _produce(self):
        try:
            with (self.output / 'inputs.jsonl').open('x') as journal, \
                    (self.output / 'sender.stdout').open('xb') as native:
                previous = 0
                target = time.monotonic()
                while not self.stop.is_set():
                    if self.source.error:
                        raise RuntimeError(self.source.error)
                    with self.source.lock:
                        item = self.source.latest
                    if not item or item[3] == previous:
                        self.stop.wait(.002)
                        continue
                    capture, utc, pixels, usb_sequence = item
                    payload = self.convert(pixels)
                    row = dict(network_id=self.sent, usb_sequence=usb_sequence,
                               payload_sha256=hashlib.sha256(payload).hexdigest(),
                               capture_monotonic=capture, capture_unix=utc,
                               feed_monotonic=time.monotonic())
                    with self.lock:
                        self.inputs[self.sent] = row
                        if len(self.inputs) > 4096:
                            self.inputs.popitem(last=False)
                    self.process.stdin.write(payload)
                    self.process.stdin.flush()
                    # Transport completion only. No NPU/OSD feedback reaches this loop.
                    while True:
                        line = self.process.stdout.readline()
                        native.write(line)
                        if not line:
                            raise RuntimeError('Native sender closed before frame completion')
                        match = re.fullmatch(rb'ASYNC_SENT frame=(\d+)\r?\n', line)
                        if match:
                            if int(match.group(1)) != self.sent:
                                raise RuntimeError('Native frame sequence mismatch')
                            break
                    row['send_done_monotonic'] = time.monotonic()
                    if self.first_completed is None:
                        self.first_completed = row
                    self.last_completed = row
                    journal.write(json.dumps(row) + '\n')
                    journal.flush()
                    self.skipped_usb += max(0, usb_sequence - previous - 1) if previous else 0
                    previous = usb_sequence
                    self.sent += 1
                    target = max(target + 1 / self.fps, time.monotonic())
                    self.stop.wait(max(0, target - time.monotonic()))
        except Exception as exc:
            self.error = repr(exc)

    def lookup(self, network_id):
        with self.lock:
            return dict(self.inputs[network_id])

    def close(self):
        self.stop.set()
        # EOF or a stalled native sender must not leave a second board client alive.
        if self.process.poll() is None:
            self.process.terminate()
        self.thread.join(5)
        self.process.wait(timeout=5)
        self.process.stdin.close()
        self.process.stdout.close()
        self.stderr.close()

    def metrics(self):
        first, last = self.first_completed, self.last_completed
        send_seconds = last['send_done_monotonic'] - first['send_done_monotonic'] if self.sent > 1 else 0
        capture_seconds = last['capture_monotonic'] - first['capture_monotonic'] if self.sent > 1 else 0
        return dict(sent_frames=self.sent, skipped_usb_samples=self.skipped_usb,
                    sender_completed_udp_datagrams=self.sent*1317,
                    transport_completed_fps=(self.sent - 1) / send_seconds if send_seconds else None,
                    usb_read_fps=(last['usb_sequence'] - first['usb_sequence']) / capture_seconds if capture_seconds else None)


class InferenceJournal:
    """Consume actual firmware text; preserve original class/confidence and identity."""

    def __init__(self, lookup, output):
        self.lookup = lookup
        self.file = Path(output).open('x')
        self.current = None
        self.last_id = self.last_generation = 0
        self.count = self.record_changes = 0
        self.first_ack = self.last_ack = None
        self.latency_sum = 0
        self.previous_boxes = None
        self.first_video = self.last_video = None
        self.first_source = self.last_source = None
        self.first_rx = self.last_rx = None
        self.ack_times = deque(maxlen=32)
        self.stage_totals = {}
        self.stage_samples = 0
        self.age_sum = self.age_max = 0

    def line(self, line, received=None):
        now = time.monotonic() if received is None else received
        if 'DIAG_FAIL' in line or 'TRAP' in line:
            raise RuntimeError('Firmware failure: ' + line.strip())
        match = re.fullmatch(r'N74_SOURCE id=([0-9a-f]+) network=([0-9a-f]+) stamp_ms=([0-9a-f]+) bank=([0-9a-f]+)', line.strip())
        if match:
            source, network, stamp, bank = [int(v, 16) for v in match.groups()]
            if source <= self.last_id:
                raise RuntimeError('Repeated/stale NPU source')
            self.current = dict(source_sequence=source, network_id=network, source_stamp_ms=stamp,
                                bank=bank, input=self.lookup(network), boxes=[])
        elif line.startswith('N74_RX '):
            self.current['rx'] = dict((key, int(value, 16)) for key, value in
                re.findall(r'(raw_bad|staged_bad|filtered|post_good|clean_commit|frame_start|frame_bad|frame_done|abort_ack|parser_packets|parser_pixels)=([0-9a-f]+)', line))
        elif line.startswith('N74_VIDEO '):
            self.current['video'] = dict((key, int(value, 16)) for key, value in
                re.findall(r'(stamp_ms|sequence|scans|updates)=([0-9a-f]+)', line))
        elif line.startswith('N74_DETECTION '):
            words = [int(v, 16) for v in re.findall(r'word=([0-9a-f]+)', line)]
            if self.current is None or len(words) != 6:
                raise RuntimeError('Detection without complete source/record')
            self.current['boxes'].append(dict(bbox=words[:4], class_id=words[4] >> 16,
                                              confidence=words[4] & 65535, raw_words=words))
        elif line.startswith('N74_OSD '):
            values = dict((key, int(value, 16)) for key, value in
                          re.findall(r'(id|generation|count|status)=([0-9a-f]+)', line))
            row = self.current
            if row is None or values['id'] != row['source_sequence'] or values['status'] != 0 or \
                    values['generation'] != self.last_generation + 1 or values['count'] != len(row['boxes']):
                raise RuntimeError('OSD/source/generation/record mismatch')
            row.update(generation=values['generation'], ack_monotonic=now,
                       capture_to_ack_seconds=now - row['input']['capture_monotonic'],
                       physical_hdmi_observation='NOT_OBSERVED', model='COCO80_REFERENCE_NOT_FACE')
            if 'video' in row:
                row['box_age_at_ack_ms'] = (row['video']['stamp_ms'] - row['source_stamp_ms']) & 0xffffffff
        elif line.startswith('N74_GRAPH '):
            if self.current is None or 'ops=0000004a' not in line:
                raise RuntimeError('Missing 74-op completion')
            self.current['graph_ops'] = 74
        elif line.startswith('N74_STAGE '):
            self.current['stage_cpu_cycles'] = dict((key, int(value, 16)) for key, value in
                re.findall(r'(prefix_cpu_cycles|graph_cpu_cycles|post_cpu_cycles|osd_cpu_cycles)=([0-9a-f]+)', line))
        elif line.startswith('N74_DONE '):
            row = self.current
            if row is None or 'generation' not in row or row.get('graph_ops') != 74:
                raise RuntimeError('DONE without complete graph and OSD record')
            row['execution'] = dict((key, int(value, 16)) for key, value in
                re.findall(r'(active_cycles|elapsed_cycles|cpu_cycles)=([0-9a-f]+)', line))
            self.file.write(json.dumps(row) + '\n')
            self.file.flush()
            values = dict(id=row['source_sequence'], generation=row['generation'])
            now = row['ack_monotonic']
            self.count += 1
            self.record_changes += self.previous_boxes is not None and row['boxes'] != self.previous_boxes
            self.previous_boxes = row['boxes']
            self.last_id, self.last_generation = values['id'], values['generation']
            identity = (row['source_sequence'], row['network_id'])
            if self.first_source is None:
                self.first_source = identity
            self.last_source = identity
            if self.first_ack is None:
                self.first_ack = now
            self.last_ack = now
            self.latency_sum += row['capture_to_ack_seconds']
            self.ack_times.append(now)
            if 'box_age_at_ack_ms' in row:
                self.age_sum += row['box_age_at_ack_ms']
                self.age_max = max(self.age_max, row['box_age_at_ack_ms'])
            if 'stage_cpu_cycles' in row:
                self.stage_samples += 1
                for key, value in row['stage_cpu_cycles'].items():
                    self.stage_totals[key] = self.stage_totals.get(key, 0) + value
                for key, value in row['execution'].items():
                    self.stage_totals[key] = self.stage_totals.get(key, 0) + value
            if 'rx' in row:
                if self.first_rx is None:
                    self.first_rx = row['rx']
                self.last_rx = row['rx']
            if 'video' in row:
                if self.first_video is None:
                    self.first_video = row['video']
                self.last_video = row['video']
            self.current = None

    def metrics(self):
        interval = (self.last_ack - self.first_ack) if self.count > 1 else 0
        video_interval = ((self.last_video['stamp_ms'] - self.first_video['stamp_ms']) & 0xffffffff) / 1000 if self.first_video else 0
        video_rates = {key: ((self.last_video[key] - self.first_video[key]) & 0xffffffff) / video_interval
                       if video_interval else None for key in ['scans', 'updates']}
        committed = ((self.last_source[0] - self.first_source[0]) & 0xffffffff) if self.first_source else 0
        attempts = ((self.last_source[1] - self.first_source[1]) & 0xffffffff) if self.first_source else 0
        rx_delta = {key: (value - self.first_rx[key]) & 0xffffffff for key, value in self.last_rx.items()} if self.first_rx else None
        return dict(inferences=self.count, inference_fps=(self.count - 1) / interval if interval else None,
                    effective_gmac_per_second=4.371456*(self.count-1)/interval if interval else None,
                    active_window_mac_utilization=4371456000*self.stage_samples/(256*self.stage_totals['active_cycles']) if self.stage_totals.get('active_cycles') else None,
                    steady_last_32_inference_fps=(len(self.ack_times)-1)/(self.ack_times[-1]-self.ack_times[0]) if len(self.ack_times)>1 else None,
                    capture_to_ack_mean_seconds=self.latency_sum / self.count if self.count else None,
                    source_age_mean_ms=self.age_sum/self.count if self.count else None,source_age_max_ms=self.age_max,
                    stage_mean_seconds={key:value/self.stage_samples/(50000000 if key in ['active_cycles','elapsed_cycles'] else 125000000)
                                        for key,value in self.stage_totals.items()} if self.stage_samples else {},
                    stage_scope='Prefix includes preprocess/op0/op1;graph includes scheduling/DDR;post is residual overlapped post;OSD includes health/UART. MAC-only and DDR-wait cycles not independently instrumented',
                    detection_record_changes=self.record_changes,
                    hdmi_scan_fps=video_rates['scans'], hdmi_input_update_fps=video_rates['updates'],
                    uncommitted_inputs_between_npu_sources=attempts - committed if self.count > 1 else None,
                    npu_skipped_committed_frames=committed - (self.count - 1) if self.count > 1 else None,
                    drop_measurement_interval='First to last completed NPU source;excludes stream edges',
                    rx_first=self.first_rx, rx_last=self.last_rx, rx_observation_deltas=rx_delta,
                    tears=None, ddr_conflicts=None,
                    physical_hdmi_observation='NOT_OBSERVED', face_qualified=False)

    def close(self):
        self.file.close()


def run_stream(port, source, convert, sender, output, duration_seconds=None, video_fps=20):
    """Use an already locked, qualified and loaded session; never open a second client.

    The caller retains the board lock/rollback responsibilities. `source` is the
    existing R13 CameraSource; `convert` is its unchanged bgr_to_rgb565_be helper.
    """
    output = Path(output)
    producer = VideoProducer(source, convert, sender, output, video_fps)
    journal = InferenceJournal(producer.lookup, output / 'inferences.jsonl')
    pending = bytearray()
    started = time.monotonic()
    deadline = started + duration_seconds if duration_seconds is not None else None
    next_status = started + 10
    checkpoint = False
    initial_fps = video_fps
    rate_change = None
    fault_window = InputFaultWindow(8)
    recoveries = dropped_frames = 0
    fault_snapshot = {}
    producer_closed = False
    error = None
    service_path = output.parent / 'LIVE_SERVICE.json'

    def report(status):
        metrics = journal.metrics()
        metrics.update(producer.metrics(), video_rate_requested=video_fps,
                       host_inference=False, host_drawing=False,status=status,error=error,
                       recoverable_drop_events=recoveries,recoverable_aborted_frames=dropped_frames,
                       fault_snapshot=fault_snapshot,
                       initial_video_rate_requested=initial_fps,rate_change=rate_change,
                       elapsed_seconds=time.monotonic()-started,checkpoint_15min=checkpoint)
        (output / 'METRICS.json').write_text(json.dumps(metrics, indent=2) + '\n')
        if service_path.exists():
            state = json.loads(service_path.read_text('utf-8'))
            state.update(status=status,updated_unix_seconds=time.time(),stop_file=str(output/'STOP'),metrics=metrics)
            service_path.write_text(json.dumps(state,indent=2)+'\n','utf-8')
        print('ASYNC_LIVE '+json.dumps({key:metrics.get(key) for key in [
            'status','elapsed_seconds','sent_frames','inferences','inference_fps','hdmi_scan_fps',
            'hdmi_input_update_fps','capture_to_ack_mean_seconds','source_age_mean_ms',
            'recoverable_aborted_frames','error']}),flush=True)
        return metrics

    try:
        with (output / 'uart.bin').open('xb') as raw:
            while (deadline is None or time.monotonic() < deadline) and not (output / 'STOP').exists():
                data = port.read(port.in_waiting or 1)
                raw.write(data)
                pending.extend(data)
                try:
                    if error is None:
                        if producer.error:
                            raise RuntimeError(producer.error)
                        if time.monotonic()-(journal.last_ack or started)>15:
                            raise RuntimeError('No completed inference for 15 seconds')
                    while b'\n' in pending:
                        end = pending.index(b'\n') + 1
                        line = bytes(pending[:end]).decode('ascii')
                        del pending[:end]
                        match=re.fullmatch(r'N74_FAULT_SNAPSHOT addr=([0-9a-f]+) data=([0-9a-f]+)\s*',line)
                        if match:
                            fault_snapshot[match.group(1)]=int(match.group(2),16)
                        if error is not None:
                            continue
                        if line.startswith('N74_RECOVERABLE_PACKET_DROP '):
                            drop = dict((key,int(value,16)) for key,value in re.findall(r'(\w+)=([0-9a-f]+)',line))
                            # Aggregate snapshots lack individual abort IDs. Charge the
                            # latest possible contiguous attempts, conservatively.
                            for attempt in range(drop['network']-drop['aborted_frames']+1,drop['network']+1):
                                fault_window.check(attempt)
                                fault_window.record(attempt)
                            recoveries += 1
                            dropped_frames += drop['aborted_frames']
                            port.write(b'c')
                            print(line.strip(),flush=True)
                        else:
                            journal.line(line)
                except Exception as exc:
                    if error is None:
                        error = repr(exc)
                        port.write(b's')
                        producer.close()
                        producer_closed = True
                        raw.flush()
                        report('FAULT_HOLD' if deadline is None else 'FAILED_PARTIAL')
                    if deadline is not None:
                        raise
                now=time.monotonic()
                if now>=next_status:
                    raw.flush()
                    if not checkpoint and now-started>=900:
                        checkpoint=True
                        if deadline is None and error is None and video_fps==20:
                            rate_change=dict(elapsed_seconds=now-started,sent_frames=producer.sent,
                                             inferences=journal.count,from_fps=20,to_fps=30)
                            producer.fps=video_fps=30
                    report('FAULT_HOLD' if error else 'RUNNING')
                    next_status=now+10
    except Exception as exc:
        error = error or repr(exc)
        raise
    finally:
        if not producer_closed:
            producer.close()
        journal.close()
        port.write(b's')
        metrics = report('FAILED_PARTIAL' if error else 'STOPPED' if deadline is None else 'COMPLETED')
    return metrics
