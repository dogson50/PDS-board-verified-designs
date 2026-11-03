"""Two distinct numerical frames using the qualified volatile board session."""
import argparse
from contextlib import ExitStack
import json
import itertools
from pathlib import Path
import re
import subprocess
import threading
import time

import npu_full74_board_run as single
import npu_full74_protocol as protocol
import npu_prefix_board_run as base
import video_three_frame as video

ROOT=Path(__file__).resolve().parent
require=base.require


def precheck():
    m=single.precheck()
    if m.get('camera'):
        continuous=m.get('continuous_runtime',False)
        require((continuous and m.get('live_runtime') and m['camera_frames']==0 or
            not continuous and 2<=m['camera_frames']<=(128 if m.get('live_runtime') else 8)) and not m.get('stream_frames'),
            'Camera must use bounded fresh captured inputs')
        require(0<=m.get('max_fcs_drops',0)<=32 and (not m.get('max_fcs_drops') or m.get('live_runtime')),
            'Bounded FCS recovery requires live runtime')
        if m.get('live_runtime'):
            parent=json.loads((ROOT/'camera_numerical_prerequisite.json').read_text('utf-8'))
            require(parent['status'].startswith('PASS_FOUR_LIVE_CAMERA_NPU74_EXACT_HEADS_POST_REARM_OSD_ACK') and
                len(parent['frames'])==4 and all(f['crc_matches']==74 and f['exact_head_bytes']==1209600 for f in parent['frames']),
                'Live runtime requires the exact four-frame camera qualification')
        return m
    require(len(m['stream_frames'])==2,'Exactly two independent frames required')
    require(m['stream_frames'][0]['input_sha256']!=m['stream_frames'][1]['input_sha256'],
        'The two frame inputs must differ')
    for frame in m['stream_frames']:
        require(base.sha(ROOT/frame['input_file'])==frame['input_sha256'],'Changed stream frame')
        require(len(frame['golden'])==74 and 0<frame['post']['kept']<=8,'Incomplete stream reference')
    return m


def run(args):
    m=precheck()
    camera=bool(m.get('camera'))
    live=bool(m.get('live_runtime'))
    continuous=bool(m.get('continuous_runtime'))
    count=m['camera_frames'] if camera else 2
    require(args.output is not None and not args.output.exists(),'Fresh result path required')
    for name,digest in m['qualified_runtime'].items():
        require(base.sha(base.RUNTIME/name)==digest,'Qualified runtime changed:'+name)
    require(base.sha(base.NATIVE)==m['native_sender_sha256'] and base.sha(base.LINK)==m['board_link_sha256'],
        'Host guard/sender changed')
    out=args.output;out.mkdir(parents=True)
    row=dict(status='STARTED',bitstream_sha256=m['bitstream_sha256'],firmware_sha256=m['firmware_sha256'],
        shared_lock_acquired=False,shared_lock_released=False,board_programmed=False,
        submitted_frames=0,frames=[],dropped_inputs=[],automatic_retry=False,automatic_rollback=False,
        flash_written=False,sd_written=False,camera=camera,live_runtime=live,continuous_runtime=continuous,
        host_inference=False,host_drawing=False)
    capture,pending,control=bytearray(),bytearray(),bytearray()
    child=None;streams=[]
    stop_file=out/'STOP'
    completed_count=0;seen_nonzero=False;last_pixels=None;last_record=None
    if continuous:
        from npu_camera_live_control import InputFaultWindow,retain_input
        fault_window=InputFaultWindow(m['max_fcs_drops'],m['fcs_drop_window_attempts'],m['max_consecutive_fcs_drops'])
        row.update(stop_file=str(stop_file),retained_samples=[])

    def stop_sender():
        if child is not None and child.poll() is None:
            child.terminate();child.wait(timeout=5)
        for stream in streams:
            stream.close()

    try:
        link=base.load('stream_link',base.LINK)
        row['link']=link.require_board_link('169.254.188.46','169.254.82.2','A4-0C-66-16-EE-E1')
        hand=base.load('stream_handoff',base.RUNTIME/'board_handoff.py')
        guard,uart,programmer=hand.load_runtime()
        import serial
        from serial.tools import list_ports
        startup=base.load('stream_startup',ROOT/'video_diag_board_run.py')
        decoder=video.decoder()
        with guard.exclusive(),ExitStack() as session:
            row['shared_lock_acquired']=True
            session.callback(stop_sender)
            peers=subprocess.run(['powershell','-NoProfile','-NonInteractive','-Command',
                "Get-CimInstance Win32_Process | Where-Object {$_.Name -match 'cdt_js|cdt_cfg_shell|openocd|native_winsock|putty|teraterm'} | Select-Object ProcessId,Name,CommandLine | ConvertTo-Json"],
                capture_output=True,text=True,timeout=20,creationflags=subprocess.CREATE_NO_WINDOW)
            (out/'peers.stdout').write_text(peers.stdout,'utf-8')
            require(peers.returncode==0 and not peers.stdout.strip(),'Active board client; stop before programming')
            hand.idle_service()
            ports=[p for p in list_ports.comports() if p.device=='COM7' and p.vid==0x10c4 and p.pid==0xea60 and p.serial_number=='0001']
            require(len(ports)==1,'COM7 identity changed')
            if camera:
                from npu_camera_source import CameraSource
                source=CameraSource()
                session.callback(source.close)
                source.frame(out,-1,retain_photo=not live)
            port=serial.Serial(port=None,baudrate=921600,timeout=.03,write_timeout=3,
                bytesize=8,parity='N',stopbits=1,xonxoff=False,rtscts=False,dsrdtr=False)
            port.port,port.dtr,port.rts='COM7',False,False
            with port:
                programmer.volatile_program(ROOT/'rc2_video_diag.sbit',args.pds_bin,out,row)
                row['download']=uart.download_image(port,(ROOT/'npu_full74.bin').read_bytes(),address=0x2000,chunk=256)

                def receive(marker,budget=10):
                    deadline=time.monotonic()+budget
                    while True:
                        i=pending.find(marker)
                        if i>=0:
                            data=bytes(pending[:i+len(marker)]);del pending[:len(data)]
                            require(b'TRAP' not in data and b'DIAG_FAIL' not in data,'Firmware failure; preserve first UART error')
                            control.extend(data)
                            return data
                        require(b'TRAP' not in pending and b'DIAG_FAIL' not in pending,'Firmware failure; preserve first UART error')
                        require(time.monotonic()<deadline,'UART timeout:'+repr(marker))
                        block=port.read(port.in_waiting or 1);capture.extend(block);pending.extend(block)

                def binary(count):
                    data=bytearray(pending[:count]);del pending[:len(data)]
                    deadline=time.monotonic()+90
                    while len(data)<count:
                        require(time.monotonic()<deadline,'Head tensor UART timeout')
                        block=port.read(min(4096,count-len(data)));capture.extend(block);data.extend(block)
                    return bytes(data)

                receive(b'N74_BEGIN real_weights=1 output_preload=0 sd=0\r\n',30)
                row['weight_transfer']=protocol.load_weights(m,(ROOT/'weights.bin').read_bytes(),receive,port.write)
                first_start=last_completed=None
                skipped_commits=0
                for frame in itertools.count() if continuous else range(count):
                    if continuous and stop_file.exists():
                        row['user_stop_requested']=True
                        break
                    expected=None if camera else m['stream_frames'][frame]
                    receive(b'N74_READY send_one_frame_then_g\r\n')
                    records=decoder.parse(control.decode('ascii'));index=max(records);before=records[index]

                    def snapshot():
                        nonlocal index
                        require(port.write(b's')==1,'Snapshot write failed')
                        receive(b'VDG_END\r\n');index+=1
                        records=decoder.parse(control.decode('ascii'))
                        require(index in records,'Missing snapshot generation')
                        return records[index]

                    if frame==0:
                        deadline=time.monotonic()+20
                        while not startup.ready_state(before):
                            require(time.monotonic()<deadline,'PHY/HDMI startup failed; no input sent')
                            time.sleep(.2);before=snapshot()
                        require(all(before['words'][a]==0 for a in [0xa0c,0xa18,0xa40,0xb0c,0xb10,0xb14]),'Not fresh video baseline')
                        command=[str(base.NATIVE),'--target-ip','169.254.82.2','--target-port','5000',
                            '--bind-ip','169.254.188.46','--width','1280','--height','720','--fps','10','--frames',str(0 if m.get('max_fcs_drops') else count),
                            '--payload-size','1400','--send-buffer-bytes','262144','--packet-gap-us','0',
                            '--packet-period-us','20','--wait-mode','high-res','--stdin-rgb565','--frame-idle-us','1000',
                            '--frame-timing-log',str(out/'sender_timing.csv')]
                        row['sender_command']=command
                        streams=[(out/'sender.stdout').open('wb'),(out/'sender.stderr').open('wb')]
                        child=subprocess.Popen(command,stdin=subprocess.PIPE,stdout=streams[0],stderr=streams[1],creationflags=subprocess.CREATE_NO_WINDOW)
                    while True:
                        attempt=row['submitted_frames']
                        if camera:
                            pixels,input_record=source.frame(out,attempt,retain_photo=(frame==0 or frame%300==0) if continuous else not live or frame in [0,count-1] or attempt%16==0)
                            if first_start is None:first_start=input_record['capture_monotonic_seconds']
                        else:
                            pixels=(ROOT/expected['input_file']).read_bytes()
                            input_record=dict(input_sha256=expected['input_sha256'])
                        errors=[]
                        submitted=time.monotonic()
                        def feed():
                            try:
                                child.stdin.write(pixels);child.stdin.flush()
                            except Exception as exc:
                                errors.append(str(exc))
                        feeder=threading.Thread(target=feed,daemon=True);feeder.start();feeder.join(3)
                        require(not feeder.is_alive() and not errors,'Sender input blocked/failed')
                        row['submitted_frames']+=1
                        prior_sequence=frame+skipped_commits
                        recovered_restart=bool(row['dropped_inputs'] and row['dropped_inputs'][-1]['network_attempt']==attempt-1 and
                            not row['dropped_inputs'][-1]['recovery']['committed_rejected'])
                        deadline=time.monotonic()+3
                        dropped=False
                        while True:
                            after=snapshot()
                            chain=(video.live_input_chain(before,after,attempt,recovered_restart) if live else
                                decoder.compare(before,after,allow_saturated_r0=camera))
                            if chain['fault_deltas']:
                                row.setdefault('first_input_failure',dict(frame=frame,network_attempt=attempt,input=input_record,chain=chain))
                                if not m.get('max_fcs_drops'):
                                    raise RuntimeError('Video input protocol failure')
                                row['last_input_failure']=dict(frame=frame,network_attempt=attempt,input=input_record,chain=chain)
                                if continuous:
                                    fault_window.check(attempt)
                                else:
                                    require(len(row['dropped_inputs'])<m['max_fcs_drops'],'FCS drop budget exhausted')
                                recovery=video.dropped_fcs_frame(before,after,prior_sequence,recovered_restart,attempt)
                                # Observe all transmitted packets and one quiet interval before reusing the slot.
                                if recovery['drained']:
                                    quiet=snapshot()
                                    tail=decoder.compare(after,quiet,allow_saturated_r0=True)
                                    recovery=video.dropped_fcs_frame(before,quiet,prior_sequence,recovered_restart,attempt)
                                    if recovery['drained'] and tail['counter_delta']['900.rx_packets']==0:
                                        row['dropped_inputs'].append(dict(network_attempt=attempt,input=input_record,
                                            recovery=recovery,recovered_monotonic_seconds=time.monotonic()))
                                        if continuous:
                                            fault_window.record(attempt)
                                            if len(row['dropped_inputs'])>1:
                                                (out/input_record['input_file']).unlink()
                                        skipped_commits+=int(recovery['committed_rejected'])
                                        before=quiet;dropped=True
                                        break
                                require(time.monotonic()<deadline,'FCS abort/drain timeout')
                                continue
                            if chain['complete_input_chain' if camera else 'complete_counter_chain'] and after['words'][0xc1c]==prior_sequence+1 and not after['words'][0xb38]&4:
                                ingress=video.committed_frame(before,after,attempt,prior_sequence%3,prior_sequence+1,allow_saturated_r0=camera,require_r0=not camera,recovered_restart=recovered_restart)
                                break
                            require(time.monotonic()<deadline,'No clean frame commit')
                        if not dropped:
                            break
                    ingress_completed=time.monotonic()
                    input_sequence=prior_sequence+1
                    offset=len(control);started=time.monotonic()
                    if first_start is None:first_start=started
                    start_command=b'g'+input_sequence.to_bytes(4,'little') if live else b'g'
                    require(port.write(start_command)==len(start_command),'NPU start UART write failed')
                    comparisons=[]
                    for head in [] if live else [58,61,64,67,70,73]:
                        gold=m['golden'][head] if camera else expected['golden'][head]
                        receive(('N74_BINARY_BEGIN op=%08x bytes=%08x\r\n'%(head,gold['bytes'])).encode(),120)
                        if head==58:completed=time.monotonic()
                        actual=binary(gold['bytes']);(out/('frame%d_op%d_actual.bin'%(frame,head))).write_bytes(actual)
                        if camera:
                            comparisons.append(dict(op=head,bytes=len(actual),sha256=base.sha(out/('frame%d_op%d_actual.bin'%(frame,head))),
                                numerical_verification='PENDING_INDEPENDENT_GOLDEN_FROM_CAPTURED_INPUT'))
                        else:
                            wanted=(ROOT/(expected['head_prefix']+'op%d_act.bin'%head)).read_bytes()
                            first=next((i for i,(a,b) in enumerate(zip(actual,wanted)) if a!=b),len(wanted))
                            comparisons.append(dict(op=head,bytes=len(actual),first_bad=first,matches=sum(a==b for a,b in zip(actual,wanted))))
                            require(actual==wanted,'Head mismatch frame%d op%d byte%d'%(frame,head,first))
                        receive(b'\r\nN74_BINARY_END\r\n')
                    if live:
                        receive(b'N74_OSD id=');receive(b'\r\n')
                        completed=time.monotonic()
                    receive(b'N74_CAMERA_LIVE_DONE ops=74 numeric_crc_checked=0 head_dump=0 post=1 sd=0 face=0\r\n' if live else
                        b'N74_CAMERA_DONE ops=74 numeric_crc_checked=0 post=1 sd=0 face=0\r\n' if camera else
                        b'N74_PASS ops=74 numeric_crc=74 post=1 sd=0 face=0\r\n')
                    if camera:
                        compute=protocol.inspect_camera_compute(control[offset:].decode('ascii'),m,input_sequence,crc_unchecked=live,generation=frame+1)
                    else:
                        current=dict(m);current['golden']=expected['golden'];current['post_reference']=dict(target=expected['post'])
                        compute=protocol.check_compute(control[offset:].decode('ascii'),current,frame+1,frame+1)
                    final=decoder.parse(control.decode('ascii'));display=final[max(final)]
                    require(not decoder.compare(after,display,allow_saturated_r0=camera)['fault_deltas'],'Video/AXI fault during inference')
                    record=dict(index=frame,network_attempt=attempt,local_commit_sequence=input_sequence,input_file=input_record.get('input_file'),input_sha256=input_record['input_sha256'],capture=input_record,input_chain=ingress,
                        compute=compute,head_comparisons=comparisons,display_interval=video.stable_display(after,display,input_sequence,allow_saturated_r0=camera,allow_unmeasured=camera),
                        measured_debug_inference_seconds=compute['cpu_cycles']/125000000.0,
                        host_observed_inference_seconds=completed-started,
                        capture_to_osd_upper_bound_seconds=completed-input_record['capture_monotonic_seconds'] if camera else None,
                        submitted_monotonic_seconds=submitted,ddr_commit_observed_monotonic_seconds=ingress_completed,
                        npu_start_monotonic_seconds=started,
                        completed_monotonic_seconds=completed)
                    completed_count=frame+1
                    if continuous:
                        keep=retain_input(frame,bool(compute['post']['kept']),seen_nonzero)
                        record['input_retained']=keep
                        if keep:
                            row['retained_samples'].append(record)
                        else:
                            (out/input_record['input_file']).unlink()
                        seen_nonzero|=bool(compute['post']['kept'])
                        last_record,last_pixels=record,pixels
                        with (out/'frames.jsonl').open('a',encoding='utf-8') as journal:
                            journal.write(json.dumps(record)+'\n')
                    if not continuous or frame<128:
                        row['frames'].append(record)
                    last_completed=completed
                    receive(('N74_REARM generation=%08x status='% (frame+1)).encode())
                    receive(b'\r\n')
                    (out/'progress.json').write_text(json.dumps(dict(status='RUNNING',completed=frame+1,requested=count,
                        submitted=row['submitted_frames'],dropped=len(row['dropped_inputs']),
                        boxes=compute['post']['kept'],detections=compute['post']['detections'],osd=compute['osd'],
                        last_completed_unix_seconds=time.time(),backend=input_record.get('backend'),
                        latency_seconds=record['capture_to_osd_upper_bound_seconds'],
                        effective_fps=(frame+1)/(completed-first_start)))+'\n','utf-8')
                    if continuous:
                        with (out/'combined.uart').open('ab') as journal:journal.write(capture)
                        capture.clear()
                        control[:]=b''
                if not continuous:
                    receive(('N74_STREAM_COMPLETE frames=%08x weights_loaded_once=1 camera=1 face=0\r\n'%count).encode() if camera else
                        b'N74_STREAM_PASS frames=2 weights_loaded_once=1 camera=0 face=0\r\n')
                child.stdin.close();require(child.wait(timeout=3)==0,'Sender failed')
                for stream in streams:stream.close()
                submitted_count=row['submitted_frames']
                require(re.search(r'DONE frames=%d\b.*datagrams=%d\b'%(submitted_count,submitted_count*1317),(out/'sender.stdout').read_text()),'Wrong sender frame count')
                row['boxes_changed']=any(a['compute']['post']['detections']!=b['compute']['post']['detections']
                    for a,b in zip(row['frames'],row['frames'][1:]))
                if not continuous:
                    require(len({f['input_sha256'] for f in row['frames']})==count,'Camera inputs are identical')
                if not camera:
                    require(row['boxes_changed'],'Dynamic expected boxes did not change')
                row['effective_fps' if live else 'debug_effective_fps']=completed_count/(last_completed-first_start)
                row['timed_seconds']=last_completed-first_start
                row['steady_completion_fps']=(completed_count-1)/(last_completed-row['frames'][0]['completed_monotonic_seconds']) if completed_count>1 else None
                row['rejected_input_frames']=len(row['dropped_inputs'])
                row['skipped_committed_inputs']=skipped_commits
                row['input_rejection_rate']=len(row['dropped_inputs'])/submitted_count
                if camera:
                    row['usb_capture_samples_in_timed_interval']=source.captured-row['frames'][0]['capture']['usb_sequence']+1
                    row['usb_samples_superseded_by_latest_frame_policy']=row['usb_capture_samples_in_timed_interval']-submitted_count
                row['timing_limit']=('Capture-to-final-OSD cadence includes raw-image retention,send,protocol snapshots,operator UART records,NPU/post/OSD;one-time weight loading excluded;no per-op CRC or head dump;not HDMI refresh rate' if live else
                    'Capture-to-final-OSD debug cadence includes send/CPU CRC/inter-frame UART head dumps;not production FPS or HDMI refresh rate')
                if live:
                    row['timing_limit']='Host USB read-completion timestamp to received actual OSD ACK;includes capture age,RGB565,send,commit observation,NPU/post/CPU;excludes one-time weights. Sequential latest-frame policy,not exposure-to-photon or HDMI refresh rate;no tensor CRC/head dumps/per-op UART'
                row['status']=('PASS_BOUNDED_LIVE_CAMERA_GRAPH74_REARM_POST_OSD_ACK_CRC_UNCHECKED_NOT_FACE' if live else
                    'CAMERA_FRAMES_EXECUTED_PENDING_INDEPENDENT_NUMERIC_AND_VISUAL' if camera else
                    'PASS_TWO_DIFFERENT_REAL_NPU_GRAPH74_REARM_POST_OSD_ACK_NOT_VISUAL_LIVE_CAMERA_FACE')
                if continuous:
                    row['status']='PASS_USER_STOPPED_CONTINUOUS_CAMERA_RUNTIME_NOT_FACE'
    except Exception as exc:
        row.update(status='FAIL_STOP_NO_RETRY',error=type(exc).__name__+': '+str(exc))
    finally:
        if continuous:
            row['completed_frames']=completed_count
            if last_record is not None:
                (out/last_record['input_file']).write_bytes(last_pixels)
                row['last_frame']=last_record
        if row['shared_lock_acquired']:row['shared_lock_released']=True
        if continuous:
            with (out/'combined.uart').open('ab') as journal:journal.write(capture)
        else:
            (out/'combined.uart').write_bytes(capture)
        (out/'control.uart').write_bytes(control)
        row['files']=[dict(path=p.name,bytes=p.stat().st_size,sha256=base.sha(p)) for p in sorted(out.iterdir()) if p.is_file()]
        (out/'RESULT.json').write_text(json.dumps(row,indent=2)+'\n','utf-8')
        print(json.dumps(row,indent=2),flush=True)
    return 0 if row['status'].startswith(('PASS_','CAMERA_FRAMES_EXECUTED_')) else 1


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action',choices=['precheck','run'])
    parser.add_argument('--output',type=Path)
    parser.add_argument('--pds-bin',type=Path,default=Path('D:/pango/PDS_2025.2-ads/bin'))
    args=parser.parse_args()
    if args.action=='precheck':print('PASS_TWO_FRAME_PACKAGE_NO_DEVICE_ACCESS',precheck()['firmware_bytes'])
    else:raise SystemExit(run(args))
