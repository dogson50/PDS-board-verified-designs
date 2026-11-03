"""Prepare an isolated async acceptance package; never connect to a board."""
import argparse
import ast
import json
import shutil
import sys

import run as c


def build(attempt=1):
    physical = json.loads((c.OUT / 'MANIFEST.json').read_text('utf-8'))['physical_candidate']
    if physical['status'] != 'ROUTED_STA_BOOT_PINS_BITSTREAM_NOT_BOARD':
        raise RuntimeError('Own routed timing/Boot/pad qualification required')
    folder = c.OUT / ('board_package_r%d' % attempt)
    folder.mkdir(exist_ok=False)
    names = ['npu_full74_board_run.py', 'npu_prefix_board_run.py', 'npu_full74_protocol.py',
             'video_three_frame.py', 'video_diag_board_run.py', 'video_diag_decode.py',
             'pc_video_sender_a092.py', 'npu_camera_source.py', 'weights.bin',
             'target_frame.rgb565', 'rollback_frozen_baseline.sbit']
    for name in names:
        shutil.copy2(c.R13 / name, folder / name)
    for name in ['npu_async.c', 'async_health.h', 'npu_full74.c', 'npu_target_osd.h',
                 'video_diag_snapshot.c', 'full74_config.h', 'start.S', 'link.ld']:
        shutil.copy2(c.OUT / 'firmware' / name, folder / name)
    for name in ['host.py', 'async_sender.exe', 'async_sender.cs', 'npu_camera_live_control.py']:
        shutil.copy2(c.OUT / 'host' / name, folder / name)
    shutil.copy2(physical['bitstream'], folder / 'rc2_video_diag.sbit')
    shutil.copy2(c.OUT / 'firmware/npu_async.bin', folder / 'npu_full74.bin')

    # Keep the qualified lock/device/program/weight-loader prefix and cleanup.
    text = (c.R13 / 'npu_two_frame_board_run.py').read_text('utf-8')
    start, end = text.index('def precheck():'), text.index('def run(args):')
    text = text[:start] + '''def precheck():
    m=single.precheck()
    require(m.get('async_video') and not m.get('continuous_runtime'),'Wrong async package')
    return m


''' + text[end:]
    start = text.index('                first_start=last_completed=None')
    end = text.index('\n    except Exception as exc:', start) + 1
    text = text[:start] + '''                from host import run_stream
                from npu_camera_source import bgr_to_rgb565_be
                row['phy_readback']=(receive(b'N74_PHY id=',10)+receive(b'\\r\\n')).decode('ascii')
                print(row['phy_readback'],flush=True)
                command=[str(ROOT/'async_sender.exe'),'--target-ip','169.254.82.2','--target-port','5000',
                    '--bind-ip','169.254.188.46','--width','1280','--height','720',
                    '--fps',str(max(30,args.video_fps) if args.until_stop else args.video_fps),'--frames','0','--payload-size','1400',
                    '--send-buffer-bytes','262144','--packet-gap-us','0','--packet-period-us','20',
                    '--wait-mode','high-res','--stdin-rgb565','--frame-idle-us','1000',
                    '--frame-timing-log',str(out/'sender_timing.csv')]
                row['sender_command']=command
                row['metrics']=run_stream(port,source,bgr_to_rgb565_be,command,out,
                    None if args.until_stop else args.duration,args.video_fps)
                row['submitted_frames']=row['metrics']['sent_frames']
                require(row['metrics']['error'] is None,'Runtime stopped after first fatal;see preserved telemetry')
                require(row['metrics']['inferences']>=2,'Fewer than two independent NPU completions')
                require(row['metrics']['hdmi_input_update_fps']>row['metrics']['inference_fps'],
                    'Video updates did not progress independently of inference')
                row['status']='PASS_ASYNC_TELEMETRY_PENDING_PHYSICAL_HDMI_NOT_FACE'
''' + text[end:]
    text = c.replace(text, "    parser.add_argument('--output',type=Path)",
        "    parser.add_argument('--output',type=Path)\n"
        "    parser.add_argument('--duration',type=float,default=30)\n"
        "    parser.add_argument('--until-stop',action='store_true')\n"
        "    parser.add_argument('--video-fps',type=float,default=20)")
    text = text.replace('PASS_TWO_FRAME_PACKAGE_NO_DEVICE_ACCESS', 'PASS_ASYNC_PACKAGE_NO_DEVICE_ACCESS')
    text = c.replace(text, '    finally:\n        if continuous:', '''    finally:
        if (out/'METRICS.json').exists():
            row['metrics']=json.loads((out/'METRICS.json').read_text('utf-8'))
            row['submitted_frames']=row['metrics']['sent_frames']
        if continuous:''')
    (folder / 'npu_async_board_run.py').write_text(text, 'utf-8')

    manifest = json.loads((c.R13 / 'PACKAGE.json').read_text('utf-8-sig'))
    manifest.update(async_video=True, continuous_runtime=False, camera_frames=0,
        bitstream_sha256=physical['bitstream_sha256'],
        firmware_sha256=c.sha(folder / 'npu_full74.bin'),
        firmware_bytes=(folder / 'npu_full74.bin').stat().st_size,
        implementation_qualification=dict(qualified_status='PASS_ROUTED_STA_BOOT_PINS_BITSTREAM_NOT_BOARD',
            bitstream_sha256=physical['bitstream_sha256'],adf_sha256=physical['adf_sha256'],
            rtl_inputs_manifest_sha256=physical.get('rtl_inputs_manifest_sha256'),
            constraints_sha256=physical.get('constraints_sha256'),cpu_hz=125000000,npu_hz=50000000),
        acceptance='Until-stop async camera/HDMI;15min checkpoint does not stop;physical visibility/lag require observation;COCO80 never Face',
        files=[dict(path=p.name,bytes=p.stat().st_size,sha256=c.sha(p))
               for p in sorted(folder.iterdir()) if p.is_file()])
    c.save(folder / 'PACKAGE.json', manifest)
    for file in folder.glob('*.py'):
        ast.parse(file.read_text('utf-8-sig'))
    c.step(folder, 'precheck', [sys.executable, '-B', 'npu_async_board_run.py', 'precheck'], 30)
    print('PREPARED_OFFLINE_NO_BOARD', folder, flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--attempt', type=int, default=1)
    build(parser.parse_args().attempt)
