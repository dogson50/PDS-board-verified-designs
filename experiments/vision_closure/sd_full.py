"""One RC firmware execution: real FatFs/SD model loading then native Graph74.

The card and DDR are models. No model bytes are preloaded into DUT memory.
The CPU enters the application, not Boot; no BOARD qualification is implied.
"""
import argparse
from pathlib import Path
import shutil
import subprocess

import run as c
import cpu
import native_rearm as nr
import release_candidate as rc
from implementation import no_other_heavy

OUT = rc.OUT / 'sd_full'
OBJ = '/tmp/c10-unified-rc1-sd-full-obj'
CARD = c.BASE.parent / 'deployment_r1/native_full_card_r1'


def cmd18_recovery():
    """Keep both failures immutable; change only the external card stimulus."""
    global OUT, OBJ
    previous = OUT
    prior = c.read(previous / 'RESULT.json')
    log = previous / 'execute_paths_r2/execute.log'
    if prior['status'] != 'FAIL_OR_BUDGET_NO_JOINT_PASS' or 'unsupported SD command 18' not in log.read_text(errors='replace'):
        raise RuntimeError('not the diagnosed CMD18 model failure')
    c.write(rc.EVIDENCE / 'SD_FULL_CMD18_FAILURE.json', prior)
    original = c.read(previous / 'PREPARED.json')
    for path, digest in original['inputs'].items():
        if c.sha(path) != digest:
            raise RuntimeError('previous joint input changed: ' + path)
    qualified = c.read(c.REPO / 'evidence/C10_FULL_MODEL_CPU_SD_20261030/PREPARED.json')
    card = next(Path(p) for p in qualified['input_sha256'] if Path(p).name == 'sd_file_card_model.sv')
    if c.sha(card) != qualified['input_sha256'][str(card)]:
        raise RuntimeError('full-volume qualified card model changed')
    OUT = rc.OUT / 'sd_full_cmd18_r3'
    OBJ = '/tmp/c10-unified-rc1-sd-cmd18-r3-obj'
    OUT.mkdir(exist_ok=False)
    (OUT / 'source').mkdir()
    rewritten = {}
    for path, digest in original['inputs'].items():
        path = Path(path)
        if path.parent == previous / 'source':
            target = OUT / 'source' / path.name
            shutil.copy2(card if path.name == card.name else path, target)
            rewritten[str(target)] = c.sha(target)
        else:
            rewritten[str(path)] = digest
    original.update(inputs=rewritten, recovery={
        'failure_log': {'path': str(log), 'sha256': c.sha(log)},
        'qualified_card': {'path': str(card), 'sha256': c.sha(card)},
        'change': 'Only external CMD18/CMD12 card model. RC RTL, application, host checks, oracle and card image unchanged.'})
    c.write(OUT / 'PREPARED.json', original)
    save({'status': 'PREPARED_NOT_EXECUTED', 'prepared_sha256': c.sha(OUT / 'PREPARED.json')})
    print('CMD18_RECOVERY_PREPARED_UNCHANGED_RC_AND_ASSERTIONS', flush=True)


def card_probe():
    m = verify()
    card = next(Path(p) for p in m['inputs'] if Path(p).name == 'sd_file_card_model.sv')
    tb = Path(__file__).resolve().with_name('tb_card_multiblock.sv')
    folder = OUT / 'card_probe'
    if folder.exists():
        if c.read(folder / 'build.json')['exit_code'] == 0:
            raise RuntimeError('preserve completed card probe')
        folder = OUT / 'card_probe_path_r2'
    folder.mkdir()
    command = ['wsl', '-d', 'Ubuntu-A', '--', 'verilator', '--binary', '--timing',
        '--assert', '-Wno-fatal', '--top-module', 'tb_card_multiblock',
        '--Mdir', '/tmp/c10-unified-card-qualified-probe-obj', '-j', '2', cpu.wsl(tb), cpu.wsl(card)]
    build_result = c.step(folder, 'build', command, 60)
    if build_result['exit_code']:
        raise RuntimeError('card probe compilation failed')
    result = c.step(folder, 'run', ['wsl', '-d', 'Ubuntu-A', '--',
        '/tmp/c10-unified-card-qualified-probe-obj/Vtb_card_multiblock',
        '+SD_IMAGE=' + cpu.wsl(Path(m['card']['path']))], 20)
    passed = result['exit_code'] == 0 and 'CARD_MODEL_MULTIBLOCK_PASS' in (folder / 'run.log').read_text(errors='replace')
    c.write(OUT / 'CARD_PROBE.json', {'status': 'PASS_CARD_MODEL_ONLY' if passed else 'FAIL',
        'build': build_result, 'run': result, 'inputs': {str(p): c.sha(p) for p in [tb, card]},
        'scope': 'External card model regression only: 3 sectors, two CMD18/CMD12 generations, byte and lane CRC at31.25MHz. Not DUT SD, DDR or BOARD.'})
    if not passed:
        raise RuntimeError('card probe failed')


def fifo_recovery():
    """Restore W2's production capacity, not a new DUT optimization."""
    global OUT, OBJ
    previous = rc.OUT / 'sd_full_cmd18_r3'
    prior = c.read(previous / 'RESULT.json')
    log = previous / 'execute_paths_r2/execute.log'
    if prior['status'] != 'FAIL_OR_BUDGET_NO_JOINT_PASS' or 'CPU=150000000 PC=84306f90 completed=0 load_bytes=131072' not in log.read_text(errors='replace'):
        raise RuntimeError('preserve diagnosed first W2 stall before recovery')
    c.write(rc.EVIDENCE / 'SD_FULL_FIFO_STALL.json', prior)
    original = c.read(previous / 'PREPARED.json')
    for path, digest in original['inputs'].items():
        if c.sha(path) != digest:
            raise RuntimeError('failed joint input changed')
    OUT = rc.OUT / 'sd_full_fifo_r4'
    OBJ = '/tmp/c10-unified-rc1-sd-fifo-r4-obj'
    OUT.mkdir(exist_ok=False)
    (OUT / 'source').mkdir()
    rewritten = {}
    for path, digest in original['inputs'].items():
        path = Path(path)
        if path.parent != previous / 'source':
            rewritten[str(path)] = digest
            continue
        target = OUT / 'source' / path.name
        if path.name == 'vision_native_sim.sv':
            text = cpu.replace(path.read_text(), '.W2_BUFDEPTH(256)', '.W2_BUFDEPTH(2048)')
            text = cpu.replace(text, 'sd_starts,sd_dones', 'sd_starts,sd_dones,sd_position,sd_fifo_level,sd_w2_count,sd_w2_burst,sd_state')
            text = cpu.replace(text, ' assign sd_starts=starts,sd_dones=dones;', ''' assign sd_starts=starts,sd_dones=dones;
 assign sd_position=cpu.u_peripherals.u_axi2sd.u_sd_dma_axis_writer.position_q;
 assign sd_fifo_level=cpu.u_peripherals.u_axi2sd.fifo_level;
 assign sd_w2_count=u_ddr.g_w2_enabled.u_wfifo_dma_w2.W0_rcnt_r2;
 assign sd_w2_burst=u_ddr.g_w2_enabled.u_wfifo_dma_w2.w0_burst_size_m;
 assign sd_state={24'd0,cpu.u_peripherals.u_axi2sd.dma_active_q,cpu.u_peripherals.u_axi2sd.sd_card_done_q,
   cpu.u_peripherals.u_axi2sd.dma_ddr_done_q,1'b0,cpu.u_peripherals.u_axi2sd.card_stat};''')
            target.write_text(text)
        elif path.name == 'sd_full_compare.cpp':
            text = cpu.replace(path.read_text(), 'uint32_t weights_crc=0,camera_crc=0;',
                'uint32_t weights_crc=0,camera_crc=0;uint64_t last_sd_activity=0,sd_stamp=0;')
            text = cpu.replace(text, '   if(ui&&ui%25000000', '''   uint64_t stamp=(uint64_t(d.sd_position)<<32)|d.sd_dones;
   if(stamp!=sd_stamp||d.sd_starts==d.sd_dones){sd_stamp=stamp;last_sd_activity=ui;}
   if(ui-last_sd_activity>1000000&&d.sd_starts>d.sd_dones){
    std::cerr<<"SD_FIRST_STALL PC="<<std::hex<<d.cpu_pc<<" state="<<d.sd_state<<std::dec
     <<" pos="<<d.sd_position<<" fifo="<<d.sd_fifo_level<<" W2_count="<<d.sd_w2_count
     <<" burst="<<d.sd_w2_burst<<" DMA="<<d.sd_starts<<"/"<<d.sd_dones<<std::endl;
    check(false,"SD DMA no source progress for1M CPU cycles");
   }
   if(ui&&ui%25000000''')
            text = cpu.replace(text, '<<" MMIO="<<mmio_r',
                '<<" SD_pos="<<d.sd_position<<" fifo="<<d.sd_fifo_level<<" W2="<<d.sd_w2_count<<"/"<<d.sd_w2_burst<<" state="<<std::hex<<d.sd_state<<std::dec<<" MMIO="<<mmio_r')
            target.write_text(text)
        else:
            shutil.copy2(path, target)
        rewritten[str(target)] = c.sha(target)
    original.update(inputs=rewritten, fifo_recovery={
        'previous_prepared': {'path': str(previous / 'PREPARED.json'), 'sha256': c.sha(previous / 'PREPARED.json')},
        'failure_log': {'path': str(log), 'sha256': c.sha(log)},
        'root': 'Harness W2_BUFDEPTH256 -> packed capacity32 beats,5bit count cannot reach required64. Native production default2048 -> packed capacity256 beats.',
        'change': 'Only harness W2 depth restored to production2048 plus read-only diagnostics and fail-closed1M CPU-cycle no-progress watchdog. RC RTL/firmware/Golden/assertions unchanged.'})
    c.write(OUT / 'PREPARED.json', original)
    shutil.copy2(previous / 'CARD_PROBE.json', OUT / 'CARD_PROBE.json')
    save({'status': 'PREPARED_NOT_EXECUTED', 'prepared_sha256': c.sha(OUT / 'PREPARED.json')})


def fix_observer():
    if (OUT / 'build.json').exists():
        raise RuntimeError('never rewrite compiled test source')
    m = verify()
    top = OUT / 'source/vision_native_sim.sv'
    if top.read_text().count('cpu.u_peripherals.u_sd.') != 6:
        raise RuntimeError('expected prebuild-only observer typo')
    folder = OUT / 'prebuild_observer_alias'
    folder.mkdir(exist_ok=False)
    shutil.copy2(top, folder / top.name)
    shutil.copy2(OUT / 'PREPARED.json', folder / 'PREPARED.json')
    top.write_text(top.read_text().replace('cpu.u_peripherals.u_sd.', 'cpu.u_peripherals.u_axi2sd.'))
    m['inputs'][str(top)] = c.sha(top)
    c.write(OUT / 'PREPARED.json', m)
    save({'status': 'PREPARED_NOT_EXECUTED', 'prepared_sha256': c.sha(OUT / 'PREPARED.json')})


def fifo_probe():
    m = verify()
    tb = Path(__file__).resolve().with_name('tb_sd_fifo_capacity.sv')
    files = [tb] + [rc.OUT / 'source' / n for n in ['WFIFOdma_v1.v', 'sfifo.v', 'dma_stream_packer.v']]
    folder = OUT / 'fifo_probe'
    if folder.exists():
        folder = OUT / 'fifo_probe_keyword_r2'
    folder.mkdir(exist_ok=False)
    results = {}
    for tool in ['verilator', 'modelsim']:
        dest = folder / tool
        dest.mkdir()
        if tool == 'verilator':
            cmd = ['wsl', '-d', 'Ubuntu-A', '--', 'verilator', '--binary', '--timing', '--assert', '-Wno-fatal',
                '--top-module', 'tb_sd_fifo_capacity', '--Mdir', '/tmp/c10-unified-fifo-capacity-obj', '-j', '2', *[cpu.wsl(p) for p in files]]
            built = [c.step(dest, 'build', cmd, 90)]
            command = ['wsl', '-d', 'Ubuntu-A', '--', '/tmp/c10-unified-fifo-capacity-obj/Vtb_sd_fifo_capacity']
        else:
            bin_dir = Path('A:/modletech64_2020.4/win64')
            built = [c.step(dest, 'vlib', [bin_dir / 'vlib.exe', 'work'], 20),
                c.step(dest, 'vlog', [bin_dir / 'vlog.exe', '-sv', '-work', 'work', *files], 30)]
            command = [bin_dir / 'vsim.exe', '-batch', '-onfinish', 'stop', 'work.tb_sd_fifo_capacity',
                '-do', 'onerror {quit -code 1}; run -all; quit -code 0']
        if any(v['exit_code'] for v in built):
            raise RuntimeError('FIFO probe compilation failed, preserve evidence')
        row = c.step(dest, 'run', command, 30)
        passed = row['exit_code'] == 0 and 'W2_CAPACITY_ROOT_CAUSE_PASS' in (dest / 'run.log').read_text(errors='replace')
        results[tool] = dict(build=built, run=row, passed=passed)
        if not passed:
            raise RuntimeError('FIFO probe failed, preserve evidence')
    proof = {'status': 'PASS_TWO_TOOLS_HARNESS_CAPACITY_ROOT_CAUSE', 'inputs': {str(p): c.sha(p) for p in files},
        'results': results, 'production_w2_words': 2048, 'scope': '2560B FIFO protocol regression; negative reduced256 deadlock reproduced, unchanged production2048 completes64+16 beats with ordered payload/masks/backpressure. Not Full74 or BOARD.'}
    c.write(OUT / 'FIFO_PROBE.json', proof)
    c.write(rc.EVIDENCE / 'SD_FIFO_CAPACITY.json', proof)


def save(row):
    c.write(OUT / 'RESULT.json', row)
    c.write(rc.EVIDENCE / 'SD_FULL.json', row)


def prepare():
    locked = rc.check_locked()
    archive = c.read(c.REPO / 'evidence/C10_FULL_MODEL_CPU_SD_20261030/ARCHIVE.json')
    for key in ['model', 'card']:
        if c.sha(archive[key]['path']) != archive[key]['sha256']:
            raise RuntimeError('original full-model input changed')
    if (OUT / 'PREPARED.json').exists() or (OUT / 'RESULT.json').exists():
        raise RuntimeError('do not overwrite an existing prepared joint test')
    if OUT.exists():
        paths = {str(p.relative_to(OUT)).replace('\\', '/') for p in OUT.rglob('*') if p.is_file()}
        if paths != {'source/vision_native_sim.sv', 'source/sd_file_card_model.sv'}:
            raise RuntimeError('unexpected partial preparation; preserve files')
        c.write(OUT / 'PREPARATION_FAILURE.json', {
            'status': 'HOST_PREPARATION_ONLY_NO_COMPILATION_OR_EXECUTION',
            'cause': 'Guarded replacement found two CRC anchors; bind explicitly to run() instead.',
            'retained_sha256': {str(p): c.sha(p) for p in OUT.rglob('*') if p.is_file()}})
    source = OUT / 'source'
    source.mkdir(parents=True, exist_ok=True)
    tested = c.read(nr.OUT / 'PREPARED.json')
    for path, digest in tested['source_sha256'].items():
        if c.sha(path) != digest:
            raise RuntimeError('CPU-qualified source changed')
    by_name = {Path(v['path']).name: Path(v['path']) for v in locked['inputs'] if v['kind'] == 'design'}
    sources = [by_name.get(Path(p).name, Path(p)) for p in tested['source_sha256'] if p.endswith(('.v', '.sv'))]
    # The already-qualified SD harness provides external pins and counters.
    top = (c.OUT / 'sd_native_r1/source/vision_native_sim.sv').read_text()
    top = cpu.replace(top, '.SD_DATA_CLK_HZ(6_250_000), .SD_IO_PIPELINE(0)',
                      '.SD_DATA_CLK_HZ(50_000_000), .SD_IO_PIPELINE(1)')
    top = cpu.replace(top, 'sd_fatfs_card_model card(', 'sd_file_card_model card(')
    top_path = source / 'vision_native_sim.sv'
    top_path.write_text(top)
    sources = [top_path if p.name == top_path.name else p for p in sources]
    card = source / 'sd_file_card_model.sv'
    shutil.copy2(CARD / card.name, card)
    sources.append(card)

    host = (nr.OUT / 'source/cpu_compare.cpp').read_text()
    host = cpu.replace(host, '#include <array>', '#include <array>\n#include <algorithm>')
    host = cpu.replace(host, 'unsigned submits=0,cpu_reports=0,frames=0,rearm_markers=0;',
        'std::vector<uint8_t>expected,load_seen;uint64_t load_bytes=0,crc_read_beats=0;bool model_ready=false;unsigned submits=0,cpu_reports=0,frames=0,rearm_markers=0;')
    a = host.index('  std::ifstream ranges(')
    b = host.index('  // Independent scalar preprocessing', a)
    host = host[:a] + '''  check(expected.size()==72378368,"full reference size");
  load_seen.assign(expected.size(),0);
  // References are host-only. All model bytes in DUT DDR remain poisoned.
''' + host[b:]
    host = cpu.replace(host, 'mem[0x2800000+((y-140)*2*1280+x*2)*3+c]',
                       'expected[((y-140)*2*1280+x*2)*3+c]')
    host = cpu.replace(host,
        'std::cout<<"NATIVE_SIM_ONLY_INIT raw_camera=2764800 static_sparse_bytes="<<loaded-camera<<" TILE4_preload=0 intermediate_preload=0 fault="<<fault<<std::endl;',
        'std::cout<<"UNIFIED_SD_INIT DUT_model_preload=0 Camera_preload=0 TILE4_preload=0 intermediate_preload=0 bytes="<<expected.size()<<std::endl;')
    host = cpu.replace(host, 'if(!prechecked){bool tile=', '''if(!model_ready){
    check(a>=0x2800000&&uint64_t(a)<0x2800000ull+expected.size(),"loader address outside model window");
    unsigned off=a-0x2800000;
    check(p[i]==expected.at(off),"SD/ZERO model byte mismatch addr="+std::to_string(a));
    check(!load_seen[off],"duplicate model initialization byte");
    load_seen[off]=1;++load_bytes;mem[a]=p[i];valid[a/16]=1;continue;
   }
   if(!prechecked){bool tile=''')
    host = cpu.replace(host, 'if(rvalid&&d.rready){rvalid=false;',
        'if(rvalid&&d.rready){if(!rcpu&&!model_ready)++crc_read_beats;rvalid=false;')
    host = cpu.replace(host, 'd.eval();time+=2;', '''d.eval();
  uint64_t target=Verilated::time()+2000;
  while(d.eventsPending()&&d.nextTimeSlot()<target){
   check(d.nextTimeSlot()>=Verilated::time(),"past SD delayed event");
   Verilated::timeInc(d.nextTimeSlot()-Verilated::time());d.eval();
  }
  Verilated::timeInc(target-Verilated::time());time+=2;''')
    host = cpu.replace(host, '   ++mmio_w;', '''   ++mmio_w;
   if(d.wr_addr_i==8&&d.wr_data_i==1&&!model_ready){
    check(load_bytes==expected.size(),"NPU start before all model bytes initialized");
    check(std::all_of(load_seen.begin(),load_seen.end(),[](uint8_t v){return v==1;}),"model byte coverage incomplete");
    check(!std::memcmp(mem.data()+0x2800000,expected.data(),expected.size()),"model final byte readback");
    check(crc(mem.data()+0x2800000,expected.size())==0xecb31740,"full logical model CRC");
    check(crc_read_beats>=expected.size()/32,"CPU CRC DDR read coverage");
    check(aw==br&&!bpending&&!wactive&&!bvalid,"model start before final AXI B");
    check(d.sd_starts>0&&d.sd_starts==d.sd_dones&&d.sd_sectors>=18342912/512,"SD loading coverage");
    model_ready=true;
    weights_crc=crc(mem.data()+0x4000000,0x4000000);camera_crc=crc(mem.data()+0x2800000,2764800);
    std::cout<<"UNIFIED_CPU_SD_FULL_MODEL_READY bytes="<<load_bytes<<" CRC=ecb31740 CPU_cycles="<<ui
     <<" CRC_AR_beats="<<crc_read_beats<<" SD_commands="<<d.sd_commands<<" sectors="<<d.sd_sectors
     <<" DMA="<<d.sd_starts<<"/"<<d.sd_dones<<" AR="<<ar<<" AW="<<aw<<" B="<<br<<std::endl;
   }''')
    host = cpu.replace(host, 'check(!fault&&completed==(frames+1)*74', 'check(model_ready&&!fault&&completed==(frames+1)*74')
    host = cpu.replace(host, 'CLOSURE_CPU_TWO_FRAME_PASS frames=2', 'UNIFIED_SD_FULL74_TWO_FRAME_PASS frames=2')
    host = cpu.replace(host,
        ' void run(const std::string&root){\n  weights_crc=crc(mem.data()+0x4000000,0x4000000);camera_crc=crc(mem.data()+0x2800000,2764800);',
        ' void run(const std::string&root){')
    host = cpu.replace(host, 'check(ui<280000000,', 'check(ui<5000000000ull,')
    host = cpu.replace(host, 'ui%5000000==0', 'ui%25000000==0')
    host = cpu.replace(host, '<<" MMIO="<<mmio_r',
        '<<" load_bytes="<<load_bytes<<" CRC_beats="<<crc_read_beats<<" SD="<<d.sd_commands<<"/"<<d.sd_sectors<<" DMA="<<d.sd_starts<<"/"<<d.sd_dones<<" MMIO="<<mmio_r')
    host = cpu.replace(host, 'check(argc>=5,"paths/mode/app required");',
        'check(argc>=6,"paths/mode/app/model-oracle required");check(std::stoul(argv[3])==0,"nominal full-volume test only");')
    host = cpu.replace(host, 'Bench b(std::stoul(argv[3]));',
        'Bench b(std::stoul(argv[3]));b.expected=load(argv[5]);')
    cpp = source / 'sd_full_compare.cpp'
    cpp.write_text(host)
    app = rc.OUT / 'firmware/sd_golden/freertos_demo.app.bin'
    files = sources + [cpp, app, rc.OUT / 'firmware/npu_service.c', rc.OUT / 'firmware/build.sh']
    prepared = {'status': 'PREPARED_NOT_EXECUTED', 'inputs': {str(p): c.sha(p) for p in files},
        'model': archive['model'], 'card': archive['card'], 'firmware': str(app),
        'rc_manifest_sha256': c.sha(rc.OUT / 'MANIFEST.json'),
        'scope': 'REAL_CPU_APP_ENTRY_FREERTOS_FATFS_NATIVE_SD50_PIPE1_SHARED_DMA_RTL_DDR_MODEL_FULL_MODEL_THEN_TWO_FULL74; no Boot execution, real card/PHY, live Camera or BOARD',
        'preloads': 'CPU application image only. No DUT model, Camera, Tensor, or output preloads.',
        'sd_parameters': {'data_clk_hz': 50000000, 'io_pipeline': 1, 'init_preclocks': 64000,
                          'rtl': 'unmodified RC AXI2SD.v; no init80 simulation shortcut'},
        'cpu_reset_boundary': locked['cpu_entry_boundary'],
        'budget_seconds': 10800}
    c.write(OUT / 'PREPARED.json', prepared)
    save({'status': 'PREPARED_NOT_EXECUTED', 'prepared_sha256': c.sha(OUT / 'PREPARED.json')})
    print('UNIFIED_FULL_SD_PREPARED_NO_PRELOAD', flush=True)


def verify():
    rc.check_locked()
    prepared = c.read(OUT / 'PREPARED.json')
    for path, digest in prepared['inputs'].items():
        if c.sha(path) != digest:
            raise RuntimeError('joint test input changed: ' + path)
    for key in ['model', 'card']:
        if c.sha(prepared[key]['path']) != prepared[key]['sha256']:
            raise RuntimeError('joint data changed')
    return prepared


def build():
    no_other_heavy()
    m = verify()
    if (OUT / 'build.json').exists():
        raise RuntimeError('do not repeat completed compilation')
    inc = [p for p in c.read(cpu.OUT / 'build.json')['command'] if p.startswith('+incdir+')]
    sources = [Path(p) for p in m['inputs'] if p.endswith(('.v', '.sv'))]
    command = ['wsl', '-d', 'Ubuntu-A', '--cd', cpu.wsl(OUT), '--', 'verilator',
        '--cc', '--exe', '--build', '--timing', '--assert', '-DPRINTF_COND=0', '-Wno-fatal',
        '--unroll-count', '1024', '--unroll-stmts', '100000', '-j', '2',
        '--top-module', 'vision_native_sim', '--Mdir', OBJ, '-o', 'sim', '-CFLAGS', '-std=c++20 -O2',
        *inc, *[cpu.wsl(p) for p in sources], cpu.wsl(OUT / 'source/sd_full_compare.cpp')]
    result = c.step(OUT, 'build', command, 480)
    save({'status': 'BUILT_NOT_EXECUTED' if not result['exit_code'] else 'FAIL_BUILD', 'build': result,
          'prepared_sha256': c.sha(OUT / 'PREPARED.json')})
    if result['exit_code']:
        raise RuntimeError('preserve first compilation failure')


def run(path_recovery=False):
    no_other_heavy()
    m = verify()
    result = c.read(OUT / 'RESULT.json')
    if path_recovery and OUT.name in ['sd_full_cmd18_r3', 'sd_full_fifo_r4']:
        if result['status'] != 'BUILT_NOT_EXECUTED':
            raise RuntimeError('one corrected joint execution only')
        if c.read(OUT / 'CARD_PROBE.json')['status'] != 'PASS_CARD_MODEL_ONLY':
            raise RuntimeError('CMD18/CMD12 recovery probe not qualified')
        if OUT.name == 'sd_full_fifo_r4' and c.read(OUT / 'FIFO_PROBE.json')['status'] != 'PASS_TWO_TOOLS_HARNESS_CAPACITY_ROOT_CAUSE':
            raise RuntimeError('production W2 capacity recovery not qualified')
    elif path_recovery:
        log = (OUT / 'execute/execute.log').read_text(errors='replace')
        if result['status'] != 'FAIL_OR_BUDGET_NO_JOINT_PASS' or '$readmem file not found' not in log or result['milestones']:
            raise RuntimeError('not the diagnosed startup ROM-path failure')
        c.write(rc.EVIDENCE / 'SD_FULL_FIRST_RUN_FAILURE.json', result)
    elif result['status'] != 'BUILT_NOT_EXECUTED':
        raise RuntimeError('one joint execution only')
    folder = OUT / ('execute_paths_r2' if path_recovery else 'execute')
    folder.mkdir(exist_ok=False)
    for rom in (c.BASE / 'native_r3').rglob('*.mem'):
        target = folder / rom.relative_to(c.BASE / 'native_r3')
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(rom, target)
    working = cpu.wsl(folder)
    if path_recovery:
        # Linux interprets "A:/..." as a relative path. Resolve the exact RC
        # ROM spelling without editing source, ROM bytes or the built binary.
        working = '/tmp/c10-unified-rc1-sd-runtime-' + {'sd_full_cmd18_r3': 'cmd18-r3', 'sd_full_fifo_r4': 'fifo-r4'}.get(OUT.name, 'r2')
        code = ('from pathlib import Path; p=Path("' + working + '"); '
                'p.mkdir(exist_ok=False); (p/"A:").symlink_to("/mnt/a",target_is_directory=True)')
        setup = c.step(folder, 'runtime_alias', ['wsl', '-d', 'Ubuntu-A', '--', 'python3', '-c', code], 20)
        if setup['exit_code']:
            raise RuntimeError('runtime alias creation failed')
        result['runtime_recovery'] = {'setup': setup, 'working_directory': working,
            'symlink': 'A: -> /mnt/a; KEEP, never recursively clean through it',
            'change': 'Path resolution only. Same compiled RTL and application, no model preload or Golden change.'}
    command = ['wsl', '-d', 'Ubuntu-A', '--cd', working, '--', 'timeout',
        '--signal=TERM', '--kill-after=5s', str(m['budget_seconds']) + 's', OBJ + '/sim',
        cpu.wsl(c.BASE.parent / 'vision_graph_r1/graph_fixtures_v2'),
        '/mnt/a/PDS-D750-c10-golden-inputs-20261028/sim/deps/workload', '0', cpu.wsl(Path(m['firmware'])),
        cpu.wsl(Path(m['model']['path'])), '+SD_IMAGE=' + cpu.wsl(Path(m['card']['path']))]
    result.update(status='RUNNING_SAME_EXECUTION_FULL_MODEL_THEN_GRAPH', command=command)
    save(result)
    step = c.step(folder, 'execute', command, m['budget_seconds'] + 30)
    log = (folder / 'execute.log').read_text(errors='replace')
    valid = step['exit_code'] == 0 and 'UNIFIED_SD_FULL74_TWO_FRAME_PASS' in log and 'UNIFIED_CPU_SD_FULL_MODEL_READY' in log and '$readmem file not found' not in log
    result.update(status='PASS_REAL_CPU_SD_FULL_MODEL_TWO_FULL74_RTL_DDR_MODEL' if valid else 'FAIL_OR_BUDGET_NO_JOINT_PASS',
        execute=step, scope=m['scope'], firmware_sha256=c.sha(m['firmware']),
        milestones=[v for v in log.splitlines() if 'PASS' in v or 'UNIFIED_CPU_SD_FULL_MODEL_READY' in v],
        last_progress=[v for v in log.splitlines() if 'CLOSURE_CPU_PROGRESS' in v][-1:],
        binary_sha256=subprocess.check_output(['wsl', '-d', 'Ubuntu-A', '--', 'sha256sum', OBJ + '/sim']).decode().split()[0])
    save(result)
    verify()
    print(result['status'], flush=True)
    if not valid:
        raise RuntimeError('joint execution incomplete; preserve first cause')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('stage', choices=['prepare', 'cmd18_recovery', 'card_probe', 'fifo_recovery', 'fix_observer', 'fifo_probe', 'build', 'run', 'verify'])
    parser.add_argument('--path-recovery', action='store_true')
    parser.add_argument('--cmd18', action='store_true', help='select preserved CMD18 recovery build')
    parser.add_argument('--production-fifo', action='store_true', help='select production W2 depth recovery')
    args = parser.parse_args()
    if args.cmd18:
        OUT = rc.OUT / 'sd_full_cmd18_r3'
        OBJ = '/tmp/c10-unified-rc1-sd-cmd18-r3-obj'
    if args.production_fifo:
        OUT = rc.OUT / 'sd_full_fifo_r4'
        OBJ = '/tmp/c10-unified-rc1-sd-fifo-r4-obj'
    if args.stage == 'run':
        run(args.path_recovery)
    else:
        globals()[args.stage]()
