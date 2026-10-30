"""Reuse the frozen native numeric oracle with actual D750/FreeRTOS control."""
import argparse
import difflib
from pathlib import Path
import re
import shutil
import run as c

HERE = Path(__file__).resolve().parent
OUT = c.OUT / 'cpu_native_r3'
OBJ = '/tmp/c10-closure-cpu-native-r3-obj'
FROZEN = c.BASE / 'native_r3/source'
OLD = c.REPO / 'evidence/c10_freertos_sim_only_20261029_r13'


def wsl(p):
    return '/mnt/' + p.as_posix()[0].lower() + p.as_posix()[2:]


def replace(text, old, new):
    if text.count(old) != 1:
        raise RuntimeError('single mechanical anchor missing: ' + old[:90])
    return text.replace(old, new)


def prepare():
    if (OUT / 'PREPARED.json').exists():
        raise RuntimeError('CPU candidate already prepared')
    OUT.mkdir(exist_ok=True)
    source = OUT / 'source'
    source.mkdir(exist_ok=True)
    native = c.read(c.REPO / 'evidence/C10_VISION_NATIVE_20261030/NATIVE_r3_fault0.json')
    sources = []
    for name, digest in native['inputs'].items():
        p = Path(name)
        if c.sha(p) != digest:
            raise RuntimeError('frozen native source mutated')
        if p.suffix in ['.v', '.sv'] and p.name != 'vision_native_sim.sv':
            sources.append(p)
    endpoint = (FROZEN / 'vision_soc_endpoint.sv').read_text()
    start = endpoint.index(' wire n_irq=')
    end = endpoint.index(' always@*begin', start)
    endpoint = endpoint[:start] + ''' wire irq_pending,irq_error_seen;
 vision_irq_events irq_events(.clock(npu_clk),.reset_n(npu_rst_n),
  .completion((k_done&&launch_op!=0)||post_done),.error_event(protocol_error),
  .ack(n_wr_en&&n_wr_addr==12'h044&&n_wr_data[0]),.pending(irq_pending),.error_seen(irq_error_seen));
 vision_irq_cdc irq_boundary(
  .source_clk(npu_clk),.source_rst_n(npu_rst_n),.destination_clk(clk),.destination_rst_n(rst_n),
  .visible(irq_pending),.error_event(1'b0),.irq(irq_o));
''' + endpoint[end:]
    endpoint = replace(endpoint, "12'h000:n_rd_data=32'h50313701;", "12'h000:n_rd_data=32'h50313702;\n   12'h044:n_rd_data={30'd0,irq_error_seen,irq_pending};")
    endpoint = replace(endpoint, "12'h02c:submit_op<=n_wr_data[6:0];", "12'h02c:submit_op<=n_wr_data[6:0];\n    12'h044:begin end")
    candidate = source / 'vision_soc_endpoint.sv'
    candidate.write_text(endpoint)
    sources = [candidate if p.name == candidate.name else p for p in sources]
    sources.append(HERE / 'vision_irq_cdc.sv')
    sources.append(HERE / 'vision_irq_events.sv')
    old_sources = (c.BASE.parent / 'boot_read_ports_r1/full74/sources.f').read_text().splitlines()
    cpu_begin = next(i for i, p in enumerate(old_sources) if p.endswith('/axi32_async_cdc.v'))
    cpu_end = next(i for i, p in enumerate(old_sources) if p.endswith('/uart_tx_phy.v'))
    selected = old_sources[cpu_begin:cpu_end + 1] + [p for p in old_sources if Path(p).name in
        ['soc_machine_timer.v', 'soc_touch_irq.v', 'soc_irq_controller.v']]
    cpu_sources = [Path('A:' + p[6:]) for p in selected]
    # CPU subsystem/peripherals in r13 are byte-for-byte the qualified native
    # SoC inputs; include the actual routed-version files to make this explicit.
    official = c.read(c.REPO / 'evidence/C10_VISION_NATIVE_20261030/SOC_SYNTHESIS.json')['inputs']
    bindings = {'cpu_ddr_storage_subsystem_freertos.v': 'cpu_ddr_storage_subsystem.v',
                'soc_peripheral_subsystem_freertos.v': 'soc_peripheral_subsystem.v'}
    differences = []
    for i, p in enumerate(cpu_sources):
        want = bindings.get(p.name, p.name)
        matches = [Path(row['path']) for row in official if Path(row['path']).name == want]
        if len(matches) == 1:
            if c.sha(p) != c.sha(matches[0]):
                differences.append({'historical': str(p), 'routed': str(matches[0]),
                    'historical_sha256': c.sha(p), 'routed_sha256': c.sha(matches[0])})
            cpu_sources[i] = matches[0]
    sources += cpu_sources
    bench = (OLD / 'tb_graph74_freertos.sv').read_text()
    declarations = bench[bench.index('wire [31:0] dma_w2_addr_base_o;'):bench.index(' cpu_ddr_storage_subsystem #(')]
    # MMIO signal declarations precede the old CPU stream declarations.
    mmio = bench[bench.index('wire  npu_wr_valid_o;'):bench.index(' wire irq;')]
    cpu = bench[bench.index(' cpu_ddr_storage_subsystem #('):bench.index(' p125_graph74_cpu_endpoint ep(')]
    cpu = cpu.replace('ui_clk', 'clk').replace('170_000_000', '125_000_000')
    native_top = (FROZEN / 'vision_native_sim.sv').read_text()
    native_top = replace(native_top, 'module vision_native_sim(', '`include "soc_address_map.vh"\nmodule vision_native_sim(')
    ports_end = native_top.index('\n);')
    ports = native_top[:ports_end]
    for name in ['wr_valid_i', 'wr_addr_i', 'wr_data_i', 'rd_valid_i', 'rd_addr_i', 'wr_rsp_ready_i', 'rd_rsp_ready_i']:
        ports = re.sub(r'input wire\s*(\[[^]]+\])?\s*' + name + r'\b', r'output wire\1 ' + name, ports)
    ports += ''',
 output wire kernel_launch,kernel_done,output wire[6:0]kernel_op,
 output wire[31:0]cpu_pc,cpu_trap_code,cpu_trap_pc,cpu_trap_value,
 output wire cpu_trap,cpu_trap_exception,irq_claim,irq_eoi,timer_irq
'''
    native_top = ports + native_top[ports_end:]
    instance = (c.REPO / 'designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/tests/shared_dma_fixture.sv').read_text()
    instance = instance[instance.index(' DMA4DDR_ctrl_v1 #'):instance.index(' // A byte-addressed')]
    for short, long in [('c1_addr','dma_w1_addr_base_o'),('c1_words','dma_w1_filesize_o'),('c1_start','dma_w1_write_start_o'),
        ('c1_valid','dma_w1_tvalid_o'),('c1_data','dma_w1_tdata_o'),('c1_strb','dma_w1_tstrb_o'),
        ('c1_ready','dma_w1_tready_i'),('c1_done','dma_w1_done_i'),('c1_error','dma_w1_error_i'),
        ('c2_addr','dma_w2_addr_base_o'),('c2_words','dma_w2_filesize_o'),('c2_start','dma_w2_write_start_o'),
        ('c2_valid','dma_w2_tvalid_o'),('c2_data','dma_w2_tdata_o'),('c2_strb','dma_w2_tstrb_o'),
        ('c2_ready','dma_w2_tready_i'),('c2_done','dma_w2_done_i'),('c2_error','dma_w2_error_i'),
        ('cr_addr','dma_r2_addr_base_o'),('cr_words','dma_r2_filesize_o'),('cr_start','dma_r2_read_start_o'),
        ('cr_ready','dma_r2_tready_o'),('cr_data','dma_r2_tdata_i'),('cr_valid','dma_r2_tvalid_i'),('cr_last','dma_r2_tlast_i')]:
        instance = re.sub(r'\b' + short + r'\b', long, instance)
    instance = instance.replace('W2_DEPTH', '256')
    a = native_top.index(' DMA4DDR_ctrl_v1 #')
    native_top = native_top[:a] + instance + '\nendmodule\n'
    at = native_top.index('p125_graph74_cpu_endpoint endpoint(.*);')
    connections = '''
 assign wr_valid_i=npu_wr_valid_o,wr_addr_i=npu_wr_addr_o,wr_data_i=npu_wr_data_o;
 assign npu_wr_ready_i=wr_ready_o,npu_wr_rsp_valid_i=wr_rsp_valid_o,wr_rsp_ready_i=npu_wr_rsp_ready_o;
 assign rd_valid_i=npu_rd_valid_o,rd_addr_i=npu_rd_addr_o,npu_rd_ready_i=rd_ready_o;
 assign npu_rd_data_i=rd_data_o,npu_rd_rsp_valid_i=rd_rsp_valid_o,rd_rsp_ready_i=npu_rd_rsp_ready_o;
 assign dma_r3_tvalid_i=0,dma_r3_tdata_i=0,dma_r3_tlast_i=0;
 assign kernel_launch=endpoint.launch&&endpoint.k_ready,kernel_done=endpoint.k_done,kernel_op=endpoint.launch_op;
 assign cpu_pc=cpu.u_cpu.core.PcPlugin_logic_harts_0_self_state;
 assign cpu_trap=cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_fsm_stateReg==4'd9;
 assign cpu_trap_exception=cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_pending_state_exception;
 assign cpu_trap_code=cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_pending_state_code;
 assign cpu_trap_pc=cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_pending_pc;
 assign cpu_trap_value=cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_pending_state_tval;
 assign irq_claim=cpu.u_irq_controller.irq_o,irq_eoi=cpu.irq_eoi,timer_irq=cpu.machine_timer_irq;
'''
    native_top = native_top[:at] + mmio + declarations + cpu.replace('.cpu_intr_i(irq)', '.cpu_intr_i(irq_o)') + connections + native_top[at:]
    top = source / 'vision_native_sim.sv'
    top.write_text(native_top)
    sources.append(top)
    (OUT / 'sources.f').write_text('\n'.join(wsl(p) for p in sources) + '\n')
    # The scalar oracle, every byte check and AXI assertions are preserved.
    host = original = (FROZEN / 'native_compare.cpp').read_text()
    host = replace(host, 'std::vector<uint8_t>mem,valid,', 'std::vector<uint8_t>priv=std::vector<uint8_t>(0x800000,0),mem,valid,')
    host = replace(host, 'bool ractive=false,wactive=false,bpending=false,prechecked=false;',
        'bool ractive=false,wactive=false,bpending=false,prechecked=false;bool rcpu=false,wcpu=false,done=false;uint64_t cpu_ar=0,cpu_aw=0,mmio_w=0,mmio_r=0,irq_edges=0,irq_acks=0,ticks=0;bool last_irq=false,last_tick=false;unsigned submits=0,cpu_reports=0;')
    host = replace(host, 'unsigned address(unsigned a){', 'unsigned address(unsigned a){')
    host = replace(host, 'void write_beat(){', 'void write_beat(){')
    host = replace(host, 'if(!prechecked){bool tile=', 'if(wcpu){priv.at(a)=p[i];continue;}\n   if(!prechecked){bool tile=')
    host = replace(host, 'wactive=true;wa=address(d.awaddr);', 'wactive=true;wcpu=d.awaddr>=0x04000000&&d.awaddr<0x04800000;if(wcpu)++cpu_aw;wa=wcpu?d.awaddr-0x04000000:address(d.awaddr);')
    host = replace(host, 'ractive=true;ra=address(d.araddr);', 'ractive=true;rcpu=d.araddr>=0x04000000&&d.araddr<0x04800000;if(rcpu)++cpu_ar;ra=rcpu?d.araddr-0x04000000:address(d.araddr);')
    host = replace(host, 'for(unsigned i=0;i<32;++i)check(valid[(ra+i)/16],"read-before-producer addr="+std::to_string(ra+i));std::memcpy(rpayload.data(),mem.data()+ra,32);',
        'if(!rcpu)for(unsigned i=0;i<32;++i)check(valid[(ra+i)/16],"read-before-producer addr="+std::to_string(ra+i));std::memcpy(rpayload.data(),(rcpu?priv.data():mem.data())+ra,32);')
    host = replace(host, 'void npu_sample(){\n  products+=d.products;', '''void npu_sample(){
  if(d.kernel_launch){check(d.kernel_op==completed,"kernel launch order");setup_op(d.kernel_op);}
  if(d.kernel_done){check(d.kernel_op==current,"kernel completion owner");finish_op(current);}
  products+=d.products;''')
    host = replace(host, 'if(up){d.clk=0;ui_prepare();d.eval();if(d.rst_n)ui_sample();}',
        'if(up){d.clk=0;ui_prepare();d.eval();if(d.rst_n){ui_sample();cpu_sample();}}')
    # Boot initialization is handled by the existing RAM, and the application
    # is placed in CPU-private DDR, never in the NPU/shared output store.
    host = replace(host, 'd.wr_valid_i=0;d.rd_valid_i=0;d.wr_rsp_ready_i=1;d.rd_rsp_ready_i=1;', '')
    start = host.index(' void run(const std::string&root){')
    end = host.index('\n};\nint main', start)
    host = host[:start] + (HERE / 'cpu_run.inc').read_text() + host[end:]
    host = replace(host, 'check(argc==4,"paths/mode required");Bench b(std::stoul(argv[3]));b.init(argv[1],argv[2]);b.run(argv[1]);',
        'check(argc>=5,"paths/mode/app required");Bench b(std::stoul(argv[3]));auto app=load(argv[4]);check(app.size()<0x500000,"app size");std::memcpy(b.priv.data()+0x300000,app.data(),app.size());b.init(argv[1],argv[2]);b.run(argv[1]);')
    cpp = source / 'cpu_compare.cpp'
    cpp.write_text(host)
    (source / 'cpu_compare.patch').write_text(''.join(difflib.unified_diff(original.splitlines(True),host.splitlines(True),fromfile='frozen_native',tofile='real_cpu_native')))
    firmware = c.OUT / 'firmware_r1/image/freertos_demo.app.bin'
    c.write(OUT / 'PREPARED.json', {'status': 'PREPARED_NOT_EXECUTED', 'source_sha256': {str(p): c.sha(p) for p in sources + [cpp, firmware]},
        'firmware': str(firmware), 'scope': 'REAL_D750_FREERTOS_NATIVE_DMA_RTL_DDR_MODEL_SIM_ONLY_RAW_CAMERA_STATIC_WEIGHTS_NO_SD_OR_BOARD',
        'irq_rtl': 'registered source and sticky error; old Route does not sign off this RTL',
        'cpu_inputs': [str(p) for p in cpu_sources], 'historical_cpu_differences_use_routed_version': differences})
    print('PREPARED_CPU_NATIVE ' + str(OUT))


def build():
    m = c.read(OUT / 'PREPARED.json')
    for p, digest in m['source_sha256'].items():
        if c.sha(p) != digest:
            raise RuntimeError('prepared CPU/native source changed')
    sources = [Path(p) for p in m['source_sha256'] if p.endswith(('.v','.sv'))]
    inc = Path('A:/PDS-D750-c10-golden-inputs-20261028/sim/deps/parent_selected/dataflow/P02_UPSTREAM/snapshot/source')
    command = ['wsl', '-d', 'Ubuntu-A', '--cd', wsl(OUT), '--', 'verilator', '--cc', '--exe', '--build', '--assert',
        '-DPRINTF_COND=0', '-Wno-fatal', '--unroll-count', '1024', '--unroll-stmts', '100000', '-j', '2',
        '--top-module', 'vision_native_sim', '--Mdir', OBJ, '-o', 'sim', '-CFLAGS', '-std=c++17 -O2',
        '+incdir+' + wsl(inc / 'cpu/core'), '+incdir+' + wsl(inc / 'soc'),
        *[wsl(p) for p in sources], wsl(OUT / 'source/cpu_compare.cpp')]
    print(c.step(OUT, 'build', command, 360))


def repair():
    archive = OUT / 'harness_port_direction_failure'
    archive.mkdir(exist_ok=False)
    for name in ['PREPARED.json', 'build.json', 'build.log', 'source', 'sources.f']:
        (OUT / name).rename(archive / name)
    prepare()


def firmware():
    folder=c.OUT/'firmware_r1'
    folder.mkdir(exist_ok=False)
    original=(c.BASE/'firmware_r2/npu_service.c').read_text()
    service=replace(original,'#define C10_ID UINT32_C(0x50313701)','#define C10_ID UINT32_C(0x50313702)')
    service=replace(service,'    ++soc_npu_irq_count;\n    SOC_IRQ_CLEAR',
        '    ++soc_npu_irq_count;\n    npu_write(0x044, 1u);\n    (void)npu_read(0x044);\n    __asm__ volatile("fence iorw, iorw" ::: "memory");\n    SOC_IRQ_CLEAR')
    (folder/'npu_service.c').write_text(service)
    (folder/'service.patch').write_text(''.join(difflib.unified_diff(original.splitlines(True),service.splitlines(True),fromfile='native_build_only',tofile='native_irq_W1C')))
    build=(c.BASE/'firmware_r2/build.sh').read_text()
    build=replace(build,wsl(c.BASE/'firmware_r2/npu_service.c'),wsl(folder/'npu_service.c'))
    (folder/'build.sh').write_bytes(build.replace('\r\n','\n').encode())
    row=c.step(folder,'build',['wsl','-d','Ubuntu-A','--','env','C10_FIRMWARE_OUT='+wsl(folder/'image'),
        'C10_RUN_MODE=GOLDEN_TEST','C10_SIM_ONLY_PRELOADED=1','bash',wsl(folder/'build.sh')],120)
    c.write(c.EVIDENCE/'FIRMWARE.json',{'status':'PASS_BUILD_ONLY' if row['exit_code']==0 else 'FAIL_BUILD',
        'step':row,'source_sha256':c.sha(folder/'npu_service.c'),'new_endpoint_ID':'0x50313702',
        'patch':'isolated driver acknowledges native completion before IRQ controller claim/EOI; numeric Golden unchanged'})
    print('FIRMWARE_BUILD',row['exit_code'])


def execute(mode, attempt=1):
    m = c.read(OUT / ('FAULT_PREPARED.json' if mode else 'PREPARED.json'))
    for p,digest in m['source_sha256'].items():
        if c.sha(p)!=digest:raise RuntimeError('executed inputs differ')
    folder = OUT / ('mode' + str(mode) + ('_r' + str(attempt) if attempt > 1 else ''))
    folder.mkdir(exist_ok=False)
    roms = {}
    for p in (c.BASE / 'native_r3').rglob('*.mem'):
        target = folder / p.relative_to(c.BASE / 'native_r3')
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(p, target)
        roms[str(target)] = c.sha(target)
    graph = c.BASE.parent / 'vision_graph_r1/graph_fixtures_v2'
    data = Path('A:/PDS-D750-c10-golden-inputs-20261028/sim/deps/workload')
    command = ['wsl', '-d', 'Ubuntu-A', '--cd', wsl(folder), '--', 'timeout', '--signal=TERM', '--kill-after=5s',
        '1200s', OBJ + ('/sim-fault' if mode else '/sim'), wsl(graph), wsl(data), str(mode), wsl(Path(m['firmware']))]
    result = c.step(folder, 'execute', command, 1220)
    log = (folder / 'execute.log').read_text(errors='replace')
    marker = 'CLOSURE_CPU_FULL74_PASS' if mode == 0 else 'CLOSURE_CPU_FAULT_PASS'
    result['status'] = 'PASS_REAL_CPU_SIM_ONLY' if result['exit_code'] == 0 and marker in log else 'FAIL_REAL_CPU_SEE_FIRST_FAILURE'
    result.update(scope=m['scope'], source_sha256=m['source_sha256'], rom_sha256=roms,
                  waveform_preload='NONE; only raw camera/static weights/Bias and CPU app, all outputs poisoned')
    c.write(c.EVIDENCE / ('CPU_MODE' + str(mode) + ('_r' + str(attempt) if attempt > 1 else '') + '.json'), result)
    print(result['status'], flush=True)


def fault_build():
    m = c.read(OUT / 'PREPARED.json')
    # Faults belong to the NPU transaction, not CPU instruction/stack traffic.
    # Preserve the already executing normal driver and its executable unchanged.
    source = OUT / 'source/cpu_compare.cpp'
    text = original = source.read_text()
    text = replace(text, 'rresponse=fault==1?2:0;', 'rresponse=fault==1&&!rcpu?2:0;')
    text = replace(text, 'bresponse=fault==2?2:0;', 'bresponse=fault==2&&!wcpu?2:0;')
    target = OUT / 'source/cpu_fault_compare.cpp'
    if target.exists():
        if (OUT / 'FAULT_PREPARED.json').exists() or target.read_text() != text:
            raise RuntimeError('fault harness already built or changed; do not rebuild')
        (OUT / 'fault_build.log').rename(OUT / 'fault_build_missing_vltstd.log')
        (OUT / 'fault_build.json').rename(OUT / 'fault_build_missing_vltstd.json')
    else:
        target.write_text(text)
    (OUT / 'source/fault_injection.patch').write_text(''.join(difflib.unified_diff(original.splitlines(True),text.splitlines(True),fromfile='normal_and_unscoped_fault',tofile='NPU_owned_fault_only')))
    command = ['wsl', '-d', 'Ubuntu-A', '--', 'g++', '-std=c++17', '-O2',
        '-I/usr/share/verilator/include', '-I/usr/share/verilator/include/vltstd', '-I' + OBJ, wsl(target),
        OBJ + '/verilated.o', OBJ + '/verilated_threads.o', OBJ + '/Vvision_native_sim__ALL.a', '-pthread', '-o', OBJ + '/sim-fault']
    result = c.step(OUT, 'fault_build', command, 90)
    if result['exit_code']:
        raise RuntimeError('fault harness link failed')
    m['source_sha256'][str(target)] = c.sha(target)
    m['fault_scope'] = 'Only NPU/shared DDR RRESP/BRESP; CPU private DDR remains functional. Normal mode is byte-for-byte control equivalent.'
    c.write(OUT / 'FAULT_PREPARED.json', m)
    print('FAULT_HARNESS_LINK_PASS_EXISTING_RTL_OBJECTS')


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('action',choices=['prepare','build','execute','repair','firmware','fault_build'])
    p.add_argument('--mode',type=int,default=0)
    p.add_argument('--attempt',type=int,default=1)
    a=p.parse_args()
    if a.action=='execute':execute(a.mode,a.attempt)
    else:globals()[a.action]()
