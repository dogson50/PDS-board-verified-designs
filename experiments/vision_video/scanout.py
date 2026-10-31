"""Close the real R0 scanout boundary; replayed CPU records are explicit stimuli."""
import argparse
import importlib.util
from pathlib import Path
import shutil

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location('video_components', HERE / 'run.py')
v = importlib.util.module_from_spec(spec)
spec.loader.exec_module(v)
c, rc = v.closure, v.rc


def run(engine, attempt):
    v.no_other_heavy()
    rc.check_locked()
    folder = v.OUT / ('scanout_' + engine + '_r' + str(attempt))
    folder.mkdir(exist_ok=True)
    if any(folder.iterdir()):
        raise RuntimeError('preserve any prior scanout source/build/run')
    joint_path = v.EVIDENCE / 'CPU_JOINT.json'
    joint = c.read(joint_path)
    if joint['status'] != 'PASS_REAL_CPU_VIDEO_GRAPH74_OSD':
        raise RuntimeError('actual CPU record provenance missing')
    joint_log = v.OUT / 'cpu_joint_r2/normal/execute.log'
    if c.sha(joint_log) != joint['log_sha256']:
        raise RuntimeError('actual CPU completion log changed')
    for path, digest in joint['source_sha256'].items():
        if c.sha(path) != digest:
            raise RuntimeError('qualified CPU input changed: ' + path)
    # First replayed result is the RGB565 input, second is the zero frame.
    records = joint['cpu_actual_records'][1:]
    if [row['count'] for row in records] != [4, 0]:
        raise RuntimeError('unexpected captured CPU records')
    record_file = folder / 'rgb565_cpu_records.hex'
    record_file.write_text(''.join('%08x\n' % word for word in records[0]['detection_words']))
    pipeline = c.read(v.EVIDENCE / 'PIPELINE_VERILATOR.json')
    paths = {Path(path).name: Path(path) for path in pipeline['source_sha256']}
    for path, digest in pipeline['source_sha256'].items():
        if c.sha(path) != digest:
            raise RuntimeError('pipeline source changed: ' + path)
    text = rc.rtl_text(paths['video_dma_fixture.sv'])
    text = v.cpu.replace(text, ' output wire w0done,w0error,w0overflow,',
        ' output wire w0done,w0error,w0overflow,\n'
        ' input wire pixclk,read_request,read_ready,output wire read_valid,read_first,read_last,\n'
        ' output wire[31:0]read_data,read_sequence,output wire read_sequence_valid,')
    text = v.cpu.replace(text, '.ENABLE_VSYNC(0)', '.ENABLE_VSYNC(1)')
    text = v.cpu.replace(text, '.ENABLE_R0(0)',
        '.ENABLE_R0(1),.R0_FRAME_DESCRIPTOR_ENABLE(1),.R0_DATAWIDTH(32),'
        '.R0_XSIZE(1280),.R0_XSTRIDE(1280),.R0_YSIZE(720),.R0_XDIV(2),.R0_BUFSIZE(3),.R0_BASEADDR(0)')
    for port, value in [('I_R0_en', 'read_request'), ('I_R0sync_en', "1'b1"),
                        ('I_R0_rclk', 'pixclk'), ('I_R0_tready', 'read_ready')]:
        text = v.cpu.replace(text, '.' + port + "(32'd0)", '.' + port + '(' + value + ')')
    for port, value in [('O_R0_tuser', 'read_first'), ('O_R0_tvalid', 'read_valid'),
                        ('O_R0_tdata', 'read_data'), ('O_R0_tlast', 'read_last')]:
        text = v.cpu.replace(text, '.' + port + '()', '.' + port + '(' + value + ')')
    text = v.cpu.replace(text, '.O_R0_sync_cnt(),', '.O_R0_sync_cnt(),\n'
        ' .O_R0_frame_sequence(read_sequence),.O_R0_frame_sequence_valid(read_sequence_valid),')
    fixture = folder / 'video_dma_fixture.sv'
    fixture.write_text(text, encoding='utf-8')
    sources = [fixture]
    for name in ['DMA4DDR_ctrl_v1.v', 'WFIFO_VIDEO.v', 'uiFDMA.v', 'WFIFOdma_v1.v',
                 'RFIFOdma_v1.v', 'RFIFO_VIDEO.v', 'sfifo.v', 'dma_stream_packer.v', 'uisetvbuf.v',
                 'hdmi_readout.sv', 'vision_detection_osd.sv']:
        source = v.OUT / 'rc2/source' / name
        if not source.exists():
            source = paths[name]
        target = folder / name
        shutil.copy2(source, target)
        sources.append(target)
    bench = folder / 'tb_ddr_scanout.sv'
    shutil.copy2(HERE / bench.name, bench)
    sources.append(bench)
    row = {'status': 'RUNNING', 'source_sha256': {str(p): c.sha(p) for p in sources},
           'cpu_result_fixture': {'origin': str(joint_path), 'sha256': c.sha(joint_path),
                'log': str(joint_log), 'log_sha256': c.sha(joint_log),
                'records': records, 'fixture_sha256': c.sha(record_file)},
           'scope': 'RTL_DDR_MODEL actual W0/AXI/R0 DMA/HDMI readout/OSD. CPU post records replayed as MMIO stimuli, not CPU or NPU execution in this run. No claim of same-run SD/inference/HDMI/BOARD.'}
    c.write(folder / 'RESULT.json', row)
    data = v.OUT / 'data'
    golden = c.read(v.OUT / 'PREPARED.json')['golden_sha256']
    video = data / 'video0.hex'
    if c.sha(video) != golden[str(video)]:
        raise RuntimeError('frozen RGB565 pixel input changed')
    row['input_sha256'] = {str(video): c.sha(video), str(record_file): c.sha(record_file)}
    plusargs = ['+DATA=' + (data.as_posix() if engine == 'modelsim' else v.cpu.wsl(data))]
    try:
        row['steps'] = v.run_component(folder, sources, 'tb_ddr_scanout', engine, 300, plusargs)
        log = (folder / 'run.log').read_text(errors='replace')
        if 'DDR_SCANOUT_PASS distinct_frames=2' not in log or not (folder / 'qualification.done').exists():
            raise RuntimeError('missing complete scanout evidence')
        row['status'] = 'PASS_' + engine.upper() + '_W0_AXI_DDR_R0_HDMI_OSD_CAPTURED_RECORD_STIMULUS'
    except Exception as error:
        row.update(status='FAIL_SEE_FIRST_CAUSE', first_failure=str(error))
        raise
    finally:
        row['logs'] = {str(p): c.sha(p) for p in folder.glob('*.log')}
        c.write(folder / 'RESULT.json', row)
        c.write(v.EVIDENCE / ('SCANOUT_' + engine.upper() + '.json'), row)
    rc.check_locked()
    print(row['status'])


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('engine', choices=['modelsim', 'verilator'])
    parser.add_argument('--attempt', type=int, default=1)
    args = parser.parse_args()
    run(args.engine, args.attempt)
