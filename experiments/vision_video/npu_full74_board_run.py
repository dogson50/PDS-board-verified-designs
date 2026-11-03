"""One separately authorized full-graph board test; default is file-only precheck."""
import argparse
import ast
from contextlib import ExitStack
import json
from pathlib import Path
import re
import subprocess
import sys
import time

import npu_prefix_board_run as base
import npu_full74_protocol as protocol
import video_three_frame as video

ROOT=Path(__file__).resolve().parent
require=base.require


def precheck():
    m=json.loads((ROOT/'PACKAGE.json').read_text('utf-8-sig'))
    target=m.get('target_osd',False)
    require(m['status']==('READY_TARGET_OSD_OFFLINE_NOT_BOARD' if target else 'READY_FULL74_OFFLINE_NOT_BOARD'),'Unqualified package')
    if m['bitstream_sha256']!=video.BIT_SHA:
        qualification=m.get('implementation_qualification',{})
        require(target and qualification.get('qualified_status')=='PASS_ROUTED_STA_BOOT_PINS_BITSTREAM_NOT_BOARD'
                and qualification.get('bitstream_sha256')==m['bitstream_sha256']
                and (qualification.get('cpu_hz'),qualification.get('npu_hz'))==(125000000,50000000),
                'New bitstream lacks its own implementation qualification')
    for item in m['files']:
        p=ROOT/item['path']
        require(p.parent==ROOT and p.is_file() and base.sha(p)==item['sha256'],'Changed package input:'+item['path'])
        if p.suffix=='.py':
            ast.parse(p.read_text('utf-8-sig'))
    if target:
        frame=ROOT/'target_frame.rgb565'
        require(frame.stat().st_size==1280*720*2 and base.sha(frame)==m['input_contract']['input_sha256'],'Changed target input')
        post=m['post_reference']['target']
        require(0<post['kept']==len(post['detections'])<=8,'Invalid target detections')
    else:
        require(m['input_contract']==video.input_contract()[0],'Changed input')
    require(m['macs']==4371456000 and len(m['golden'])==74,'Incomplete graph')
    payload=(ROOT/'weights.bin').read_bytes()
    require(len(payload)==m['real_weight_transport_bytes'] and base.sha(ROOT/'weights.bin')==m['weights_sha256'],'Changed weight payload')
    return m


def run(args):
    target=json.loads((ROOT/'PACKAGE.json').read_text('utf-8-sig')).get('target_osd',False)
    require(args.authorize_target_osd if target else args.authorize_full74,
            'Explicit new target-OSD board authorization required' if target else 'Explicit new Full74 board authorization required')
    require(args.output is not None and not args.output.exists(),'Fresh result path required')
    m=precheck()
    for name,digest in m['qualified_runtime'].items():
        require(base.sha(base.RUNTIME/name)==digest,'Qualified runtime changed:'+name)
    require(base.sha(base.NATIVE)==m['native_sender_sha256'] and base.sha(base.LINK)==m['board_link_sha256'],'Host guard/sender changed')
    out=args.output
    out.mkdir(parents=True)
    row=dict(status='STARTED',bitstream_sha256=m['bitstream_sha256'],firmware_sha256=m['firmware_sha256'],
        shared_lock_acquired=False,shared_lock_released=False,board_programmed=False,submitted_frames=0,
        npu_start_requested=False,automatic_retry=False,automatic_rollback=False,flash_written=False,sd_written=False,
        head_comparisons=[])
    capture,pending,control=bytearray(),bytearray(),bytearray()
    child=None
    streams=[]

    def stop_sender():
        if child is not None and child.poll() is None:
            child.terminate()
            child.wait(timeout=5)
        for stream in streams:
            stream.close()

    try:
        link=base.load('full_link',base.LINK)
        row['link']=link.require_board_link('169.254.188.46','169.254.82.2','A4-0C-66-16-EE-E1')
        hand=base.load('full_handoff',base.RUNTIME/'board_handoff.py')
        guard,uart,programmer=hand.load_runtime()
        import serial
        from serial.tools import list_ports
        startup=base.load('full_startup',ROOT/'video_diag_board_run.py')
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
                            data=bytes(pending[:i+len(marker)])
                            del pending[:i+len(marker)]
                            require(b'TRAP' not in data and b'DIAG_FAIL' not in data,'Firmware failure; preserve first UART error')
                            control.extend(data)
                            return data
                        require(b'TRAP' not in pending and b'DIAG_FAIL' not in pending,'Firmware failure; preserve first UART error')
                        require(time.monotonic()<deadline,'UART timeout:'+repr(marker))
                        block=port.read(port.in_waiting or 1)
                        capture.extend(block)
                        pending.extend(block)

                def binary(count):
                    data=bytearray(pending[:count])
                    del pending[:len(data)]
                    deadline=time.monotonic()+90
                    while len(data)<count:
                        require(time.monotonic()<deadline,'Head tensor UART timeout')
                        block=port.read(min(4096,count-len(data)))
                        capture.extend(block)
                        data.extend(block)
                    return bytes(data)

                receive(b'N74_BEGIN real_weights=1 output_preload=0 sd=0\r\n',30)
                row['weight_transfer']=protocol.load_weights(m,(ROOT/'weights.bin').read_bytes(),receive,port.write)
                receive(b'N74_READY send_one_frame_then_g\r\n')
                records=decoder.parse(control.decode('ascii'))
                require(set(records)=={0},'Missing baseline')
                index=0

                def snapshot():
                    nonlocal index
                    require(port.write(b's')==1,'Snapshot write failed')
                    receive(b'VDG_END\r\n')
                    index+=1
                    records=decoder.parse(control.decode('ascii'))
                    require(set(records)==set(range(index+1)),'Snapshot generation incomplete')
                    return records[index]

                before=records[0]
                deadline=time.monotonic()+20
                while not startup.ready_state(before):
                    require(time.monotonic()<deadline,'PHY/HDMI startup failed; no input sent')
                    time.sleep(.2)
                    before=snapshot()
                require(all(before['words'][a]==0 for a in [0xa0c,0xa18,0xa40,0xb0c,0xb10,0xb14]),'Not fresh video baseline')
                command=[str(base.NATIVE),'--target-ip','169.254.82.2','--target-port','5000',
                    '--bind-ip','169.254.188.46','--width','1280','--height','720','--fps','10','--frames','1',
                    '--payload-size','1400','--send-buffer-bytes','262144','--packet-gap-us','0',
                    '--packet-period-us','20','--wait-mode','high-res','--stdin-rgb565','--frame-idle-us','1000',
                    '--frame-timing-log',str(out/'sender_timing.csv')]
                row['sender_command']=command
                streams=[(out/'sender.stdout').open('wb'),(out/'sender.stderr').open('wb')]
                child=subprocess.Popen(command,stdin=subprocess.PIPE,stdout=streams[0],stderr=streams[1],creationflags=subprocess.CREATE_NO_WINDOW)
                child.communicate((ROOT/'target_frame.rgb565').read_bytes() if target else video.frame565(0),timeout=5)
                row['submitted_frames']=1
                require(child.returncode==0,'Sender failed; no NPU start')
                for stream in streams:
                    stream.close()
                require(re.search(r'DONE frames=1\b.*datagrams=1317\b',(out/'sender.stdout').read_text()),'Wrong input packet count')
                deadline=time.monotonic()+3
                while True:
                    after=snapshot()
                    chain=decoder.compare(before,after)
                    require(not chain['fault_deltas'],'Input protocol failure; no NPU start')
                    if chain['complete_counter_chain'] and after['words'][0xc1c]==1 and not after['words'][0xb38]&4:
                        row['input_chain']=video.committed_frame(before,after,0,0,1)
                        break
                    require(time.monotonic()<deadline,'No clean input commit')
                require(port.write(b'g')==1,'NPU start UART write failed')
                row['npu_start_requested']=True
                if m.get('diagnostic_input_dump'):
                    for region in m['diagnostic_regions']:
                        receive(('N74_DIAGNOSTIC_BEGIN region=%08x address=%08x bytes=%08x\r\n'%
                                 (region['id'],region['address'],region['bytes'])).encode(),120)
                        actual=binary(region['bytes'])
                        (out/('diagnostic_region%d.bin'%region['id'])).write_bytes(actual)
                        receive(b'\r\nN74_DIAGNOSTIC_END\r\n')
                    receive(b'N74_DIAGNOSTIC_DONE numerical_pass_not_claimed=1\r\n')
                    row['status']='DIAGNOSTIC_CAPTURED_NO_NUMERIC_PASS'
                    return 0
                if m.get('verify_tile_bytes'):
                    dump_start=time.monotonic()
                    receive(b'N74_DIAGNOSTIC_BEGIN region=00000001 address=90400000 bytes=00640000\r\n',120)
                    actual=binary(6553600)
                    (out/'input_tile_actual.bin').write_bytes(actual)
                    receive(b'\r\nN74_DIAGNOSTIC_END\r\n')
                    expected=(ROOT/'input_tile.bin').read_bytes()
                    first=next((i for i,(a,b) in enumerate(zip(actual,expected)) if a!=b),len(expected))
                    row['tile_comparison']=dict(bytes=len(actual),first_bad=first,
                        cpu_address=hex(0x90400000+first) if first<len(expected) else None,
                        actual_byte=actual[first] if first<len(expected) else None,
                        expected_byte=expected[first] if first<len(expected) else None,
                        known_failure_address='0x90560ed1',known_failure_actual=actual[0x160ed1],
                        known_failure_expected=expected[0x160ed1])
                    require(actual==expected,'TILE4 mismatch at CPU '+hex(0x90400000+first))
                    require(port.write(b'v')==1,'TILE4 acceptance UART write failed')
                    row['tile_readback_seconds']=time.monotonic()-dump_start
                    row['cycle_timing_basis']='Input UART dump/acceptance excluded;debug inference counters,not end-to-end FPS'
                for op in [58,61,64,67,70,73]:
                    gold=m['golden'][op]
                    receive(('N74_BINARY_BEGIN op=%08x bytes=%08x\r\n'%(op,gold['bytes'])).encode(),120)
                    actual=binary(gold['bytes'])
                    (out/('op%d_actual.bin'%op)).write_bytes(actual)
                    expected=(ROOT/('op%d_act.bin'%op)).read_bytes()
                    first=next((i for i,(a,b) in enumerate(zip(actual,expected)) if a!=b),len(expected))
                    row['head_comparisons'].append(dict(op=op,bytes=len(actual),first_bad=first,matches=sum(a==b for a,b in zip(actual,expected))))
                    require(actual==expected,'Head tensor mismatch op%d byte%d'%(op,first))
                    receive(b'\r\nN74_BINARY_END\r\n')
                receive(b'N74_PASS ops=74 numeric_crc=74 post=1 sd=0 face=0\r\n')
                text=control.decode('ascii')
                row['compute']=protocol.check_compute(text,m)
                final=decoder.parse(text)
                require(not decoder.compare(after,final[max(final)])['fault_deltas'],'Video/AXI fault during inference')
                if target:
                    row['display_interval']=video.stable_display(after,final[max(final)],1)
                row['status']=('PASS_REAL_CPU_GRAPH74_NONZERO_POST_OSD_ACK_NOT_VISUAL_FACE_SD_OR_REARM' if target else
                               'PASS_REAL_CPU_GRAPH74_CRC74_EXACT_HEADS_POST_COLORBAR_NOT_SD_FACE_OR_REARM')
    except Exception as error:
        row.update(status='FAIL_STOP_NO_RETRY',error=type(error).__name__+': '+str(error))
    finally:
        if row['shared_lock_acquired']:
            row['shared_lock_released']=True
        (out/'combined.uart').write_bytes(capture)
        (out/'control.uart').write_bytes(control)
        row['files']=[dict(path=p.name,bytes=p.stat().st_size,sha256=base.sha(p)) for p in sorted(out.iterdir()) if p.is_file()]
        (out/'RESULT.json').write_text(json.dumps(row,indent=2)+'\n','utf-8')
        print(json.dumps(row,indent=2),flush=True)
    return 0 if row['status'].startswith('PASS_REAL') else 1


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action',choices=['precheck','run'],default='precheck',nargs='?')
    parser.add_argument('--authorize-full74',action='store_true')
    parser.add_argument('--authorize-target-osd',action='store_true')
    parser.add_argument('--output',type=Path)
    parser.add_argument('--pds-bin',type=Path,default=Path('D:/pango/PDS_2025.2-ads/bin'))
    args=parser.parse_args()
    if args.action=='precheck':
        m=precheck()
        print('PASS_OFFLINE_NO_DEVICE_ACCESS',m['firmware_bytes'])
        return 0
    return run(args)


if __name__=='__main__':
    try:
        raise SystemExit(main())
    except Exception as error:
        print('STOP:',error,file=sys.stderr)
        raise SystemExit(1)
