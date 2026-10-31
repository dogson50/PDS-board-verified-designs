"""Bounded real CPU/W0/Graph74/post/OSD test; frozen RC1 remains read only."""
import argparse
import difflib
from pathlib import Path
import re
import shutil
import subprocess
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / 'vision_closure'))
import cpu
import run as c
import release_candidate as rc
from implementation import no_other_heavy

OUT = c.OUT.parent / 'vision_video_r1/cpu_joint_r2'
VIDEO = OUT.parent
OBJ = '/tmp/c10-video-cpu-joint-r2-obj'
OLD = c.OUT / 'dynamic_frames_r1'


def prepare():
    rc.check_locked()
    OUT.mkdir(exist_ok=False)
    source = OUT / 'source'
    source.mkdir()
    m = c.read(c.OUT / 'native_rearm_r1/PREPARED.json')
    sources = []
    for p, digest in m['source_sha256'].items():
        p = Path(p)
        if c.sha(p) != digest:
            raise RuntimeError('qualified CPU input mutated: ' + str(p))
        if p.suffix not in ['.sv', '.v'] or p.name == 'vision_native_sim.sv':
            continue
        candidate = VIDEO / 'rc2/source' / p.name
        sources.append(candidate if candidate.exists() else p)
    for name in ['vision_video32_reader.sv', 'vision_video_lease.sv',
                 'vision_detection_osd.sv', 'pc_w0_admission.sv']:
        sources.append(VIDEO / 'rc2/source' / name)
    top = original = rc.rtl_text(c.OUT / 'cpu_native_r3/source/vision_native_sim.sv')
    top = cpu.replace(top, ' output wire cpu_trap,cpu_trap_exception,irq_claim,irq_eoi,timer_irq',
        ''' input wire video_start_i,video_valid_i,video_first_i,video_last_i,
 input wire[31:0]video_data_i,
 output wire video_slot_ready_o,video_frame_enable_o,video_commit_o,video_write_error_o,
 output wire video_overflow_o,video_frame_valid_o,video_paused_o,video_fault_o,
 input wire osd_frame_boundary_i,osd_de_i,input wire[10:0]osd_pixel_x_i,osd_pixel_y_i,
 input wire[23:0]osd_rgb_i,output wire osd_de_o,output wire[23:0]osd_rgb_o,
 output wire[31:0]osd_display_id,osd_generation,output wire osd_error,
 output wire cpu_trap,cpu_trap_exception,irq_claim,irq_eoi,timer_irq''')
    top = cpu.replace(top, 'p125_graph74_cpu_endpoint endpoint(.*);', '''
 wire video_request_o,video_release_o,video_fault_i,video_frame_valid_i;
 wire[31:0]video_frame_base_i,video_frame_id_i;
 wire osd_cfg_wr_o;wire[11:0]osd_cfg_addr_o,osd_cfg_rd_addr_o;
 wire[31:0]osd_cfg_data_o,osd_cfg_rd_data_i;
 wire video_quiet,video_abort;wire[2:0]video_ring;
 reg[2:0]ring_meta=1,ring_sync=1;reg[7:0]video_bank=0;
 reg video_commit_toggle=0;
 pc_w0_admission #(.PREPARSER_FENCE(1),.ENABLE_PAUSE(1)) admission(
  .clk(clk),.rst_n,.frame_start(video_start_i),.frame_bad(1'b0),.fifo_overflow(video_overflow_o),
  .pixel_valid(video_valid_i),.pixel_last(video_last_i),.commit_toggle(video_commit_toggle),
  .abort_done_toggle(1'b0),.packet0_pending(1'b0),.pause_i(video_paused_o),.quiet_o(video_quiet),
  .can_start_frame(video_slot_ready_o),.frame_enable(video_frame_enable_o),
  .abort_toggle(video_abort),.write_ring(video_ring),.debug_word());
 always@(posedge clk)begin
  if(!rst_n)begin ring_meta<=1;ring_sync<=1;video_bank<=0;video_commit_toggle<=0;end
  else begin
   ring_meta<=video_ring;ring_sync<=ring_meta;
   case(ring_sync)1:video_bank<=0;2:video_bank<=1;4:video_bank<=2;default:;endcase
   if(video_commit_o)video_commit_toggle<=~video_commit_toggle;
  end
 end
 vision_video_lease lease(.uclk(clk),.urst_n(rst_n),.nclk(npu_clk),.nrst_n(npu_rst_n),.pclk(clk),.prst_n(rst_n),
  .frame_done(video_commit_o),.frame_error(video_write_error_o),.frame_buf(u_ddr.O_diag_w0_bufn),
  .pause_parser(video_paused_o),.parser_quiet(video_quiet),.start(video_request_o),.release_frame(video_release_o),
  .frame_valid(video_frame_valid_i),.frame_base(video_frame_base_i),.frame_id(video_frame_id_i),.fault(video_fault_i),.busy());
 assign video_frame_valid_o=video_frame_valid_i;assign video_fault_o=video_fault_i;
 vision_detection_osd osd(.nclk(npu_clk),.nrst_n(npu_rst_n),.pclk(clk),.prst_n(rst_n),
  .cfg_wr(osd_cfg_wr_o),.cfg_addr(osd_cfg_addr_o),.cfg_data(osd_cfg_data_o),
  .cfg_rd_addr(osd_cfg_rd_addr_o),.cfg_rd_data(osd_cfg_rd_data_i),
  .frame_boundary(osd_frame_boundary_i),.pixel_x(osd_pixel_x_i),.pixel_y(osd_pixel_y_i),
  .de_i(osd_de_i),.rgb_i(osd_rgb_i),.hs_i(1'b0),.vs_i(1'b0),.hs_o(),.vs_o(),
  .de_o(osd_de_o),.rgb_o(osd_rgb_o),.displayed_frame_id(osd_display_id),
  .display_age(),.display_generation(osd_generation),.protocol_error(osd_error));
 p125_graph74_cpu_endpoint #(.VIDEO_INPUT(1)) endpoint(.*);''')
    top = cpu.replace(top, '.ENABLE_W0(0),',
        '.ENABLE_W0(1),.W0_PACKET_MODE(1),.W0_XSIZE(1280),.W0_XSTRIDE(1280),.W0_YSIZE(720),')
    for name, value in [('en', "1'b1"), ('wclk', 'clk'), ('tuser', 'video_first_i&&video_frame_enable_o'),
                        ('tvalid', 'video_valid_i&&video_frame_enable_o'),
                        ('tdata', 'video_data_i'), ('tlast', 'video_last_i&&video_frame_enable_o'),
                        ('buf', 'video_bank')]:
        top = cpu.replace(top, '.I_W0_' + name + "(32'd0)", '.I_W0_' + name + '(' + value + ')')
    top = cpu.replace(top, '.O_W0_tready(),', ".I_W0_abort_toggle(1'b0),.O_W0_abort_done_toggle(),\n"
        ' .O_W0_tready(),.O_diag_w0_done(video_commit_o),\n'
        ' .O_diag_w0_error(video_write_error_o),.O_diag_w0_full(video_overflow_o),')
    (source / 'vision_native_sim.sv').write_text(top, encoding='utf-8')
    (source / 'top.patch').write_text(''.join(difflib.unified_diff(original.splitlines(True), top.splitlines(True))), encoding='utf-8')
    sources.append(source / 'vision_native_sim.sv')

    host = original = (OLD / 'cpu_compare.cpp').read_text(encoding='utf-8')
    host = cpu.replace(host, 'records[2]', 'records[3]')
    host = cpu.replace(host, ' explicit Bench(unsigned mode)', '\n' + (HERE / 'cpu_video_support.inc').read_text() + '\n explicit Bench(unsigned mode)')
    host = cpu.replace(host, 'preseen.assign((6553600+1228800)/16,0);', 'prepare_capture(0);preseen.assign((6553600+1228800)/16,0);')
    host = cpu.replace(host, 'if(wcpu){priv.at(a)=p[i];continue;}',
        'if(wcpu){priv.at(a)=p[i];continue;}\n   if(wvideo){unsigned vi=video_index(a);check(!video_seen[vi],"duplicate W0 byte");video_mem[vi]=p[i];video_seen[vi]=1;++video_write_bytes;continue;}')
    host = cpu.replace(host, 'void ui_prepare(){', 'void ui_prepare(){\n  video_prepare();')
    host = cpu.replace(host, 'if(!rcpu)for(unsigned i=0;i<32;++i)check(valid[(ra+i)/16],"read-before-producer addr="+std::to_string(ra+i));std::memcpy(rpayload.data(),(rcpu?priv.data():mem.data())+ra,32);',
        '''if(rvideo){for(unsigned i=0;i<32;++i)check(video_seen[video_index(ra+i)],"video read before W0 write");std::memcpy(rpayload.data(),video_mem.data()+video_index(ra),32);video_read_bytes+=32;}
   else {if(!rcpu)for(unsigned i=0;i<32;++i)check(valid[(ra+i)/16],"read-before-producer addr="+std::to_string(ra+i));
    check(rcpu||ra<0x2800000||ra>=0x2800000+2764800,"obsolete packed camera source read");std::memcpy(rpayload.data(),(rcpu?priv.data():mem.data())+ra,32);}''')
    host = cpu.replace(host, 'wa=wcpu?d.awaddr-0x04000000:address(d.awaddr);',
        'wvideo=is_video(d.awaddr);if(wvideo)++video_aw;wa=wcpu?d.awaddr-0x04000000:wvideo?d.awaddr:address(d.awaddr);')
    host = cpu.replace(host, 'ra=rcpu?d.araddr-0x04000000:address(d.araddr);',
        'rvideo=is_video(d.araddr);if(rvideo)++video_ar;ra=rcpu?d.araddr-0x04000000:rvideo?d.araddr:address(d.araddr);')
    host = cpu.replace(host, 'void ui_sample(){', 'void ui_sample(){\n  video_sample();')
    host = cpu.replace(host, 'check(frames>0||!std::memcmp(mem.data()+0x400000,gold.data(),6553600),',
        'check(!std::memcmp(mem.data()+0x400000,input_tile.data(),6553600),')
    host = cpu.replace(host, 'check(frames>0||!std::memcmp(mem.data()+0x2400000,resize.data(),resize.size()),',
        'check(!std::memcmp(mem.data()+0x2400000,resize.data(),resize.size()),')
    host = cpu.replace(host, 'check(frames>0||p[i]==(tile?gold[a-0x400000]:resize[a-0x2400000]),',
        'check(p[i]==(tile?input_tile[a-0x400000]:resize[a-0x2400000]),')
    host = cpu.replace(host, '(frames==1&&v==0x600d1fce)', '(frames>0&&v==0x600d1fce)')
    host = cpu.replace(host, 'else check(crc(mem.data()+ops[73].dst,ops[73].bytes)!=first_output_crc,"zero input final tensor did not change");',
        'else if(frames==3)check(crc(mem.data()+ops[73].dst,ops[73].bytes)!=first_output_crc,"zero input final tensor did not change");')
    begin = host.index('     if(reported==2){')
    end = host.index('\n    }\n    if((v&0xff000000)==0x92000000)', begin)
    host = host[:begin] + host[end:]
    host = cpu.replace(host, '    if((v&0xff000000)==0x92000000){',
        '    if((v&0xff000000)==0x95000000)begin_render(v&255);\n    if((v&0xff000000)==0x92000000){')
    host = cpu.replace(host, 'check(frames==1&&rearm_markers==0&&(v&255)==1,"CPU rearm generation");',
        'check(frames<3&&frames==rearm_markers+1&&(v&255)==frames,"CPU rearm generation");')
    host = cpu.replace(host, 'check(reported==1&&!reporting,"new frame before CPU results retained");\n     std::memset(mem.data()+0x2800000,0,2764800);\n     camera_crc=crc(mem.data()+0x2800000,2764800);',
        'check(reported==frames&&!reporting,"new frame before CPU results retained");prepare_capture(frames);')
    host = cpu.replace(host, 'ui<280000000', 'ui<440000000')
    (source / 'cpu_compare.cpp').write_text(host, encoding='utf-8')
    (source / 'host.patch').write_text(''.join(difflib.unified_diff(original.splitlines(True), host.splitlines(True))), encoding='utf-8')

    firmware = OUT / 'firmware'
    firmware.mkdir()
    service = (OLD / 'firmware/npu_service.c').read_text()
    service = cpu.replace(service, '0x50313703', '0x50313704')
    marker = 'void soc_npu_task(void *argument)'
    service = cpu.replace(service, marker, '''static int submit_osd(void)
{
    uint32_t id=npu_read(0x0b8);
    if(id==0u || (npu_read(0x700)&1u)) return -1;
    npu_write(0x700,1u);npu_write(0x704,id);
    unsigned count=soc_npu_result.count>8u?8u:soc_npu_result.count;
    npu_write(0x708,count);
    for(unsigned i=0;i<count;++i) {
        const struct c10_detection *d=&soc_npu_result.detections[i];
        npu_write(0x70c,i);npu_write(0x710,(uint32_t)d->x1);npu_write(0x714,(uint32_t)d->y1);
        npu_write(0x718,(uint32_t)d->x2);npu_write(0x71c,(uint32_t)d->y2);
    }
    __asm__ volatile("fence iorw, iorw" ::: "memory");
    npu_write(0x700,2u);
    for(unsigned n=0;n<200000u;++n) {
        uint32_t status=npu_read(0x700);
        if(status&4u) return -2;
        if(!(status&1u)&&npu_read(0x728)==id) return 0;
    }
    return -3;
}

''' + marker)
    service = cpu.replace(service, 'frame<2u', 'frame<3u')
    service = cpu.replace(service, '        if(frame==0u && native_rearm()!=0) {',
        '''        if(submit_osd()!=0) {npu_write(0x0f0,UINT32_C(0xbad09001));break;}
        npu_write(0x0f0,UINT32_C(0x95000000)|frame);
        if(frame<2u && native_rearm()!=0) {''')
    (firmware / 'npu_service.c').write_text(service)
    build = (OLD / 'firmware/build.sh').read_text()
    build = cpu.replace(build, cpu.wsl(OLD / 'firmware/npu_service.c'), cpu.wsl(firmware / 'npu_service.c'))
    (firmware / 'build.sh').write_bytes(build.replace('\r\n', '\n').encode())
    (OUT / 'sources.f').write_text('\n'.join(cpu.wsl(p) for p in sources) + '\n')
    c.write(OUT / 'PREPARED.json', {'status': 'PREPARED_NOT_PASS', 'source_sha256': {
        str(p): c.sha(p) for p in sources + [source / 'cpu_compare.cpp', firmware / 'npu_service.c', firmware / 'build.sh']},
        'scope': 'SIM_ONLY weights; RTL_DDR_MODEL actual W0 pixels, CPU/FreeRTOS, native shared DMA, Graph74 and actual CPU post-to-OSD. Functional display raster stimulus; no SD same-run, real R0 HDMI scanout or BOARD.',
        'golden': ['original RGB888 diagnostic W0 frame: complete independent numeric Golden',
                   'actual RGB565 and zero: independent preprocessing, compute metamorphic/protocol only'],
        'rc1_preserved': True})


def run(stage):
    no_other_heavy()
    rc.check_locked()
    m = c.read(OUT / 'PREPARED.json')
    for p, digest in m['source_sha256'].items():
        if c.sha(p) != digest:
            raise RuntimeError('prepared source changed: ' + p)
    if (OUT / (stage + '.json')).exists():
        raise RuntimeError('preserve bounded first run')
    if stage == 'firmware':
        command = ['wsl', '-d', 'Ubuntu-A', '--', 'env',
            'C10_FIRMWARE_OUT=' + cpu.wsl(OUT / 'firmware/image'), 'C10_RUN_MODE=GOLDEN_TEST',
            'C10_SIM_ONLY_PRELOADED=1', 'bash', cpu.wsl(OUT / 'firmware/build.sh')]
        budget = 120
    elif stage == 'build':
        include = Path('A:/PDS-D750-c10-golden-inputs-20261028/sim/deps/parent_selected/dataflow/P02_UPSTREAM/snapshot/source')
        command = ['wsl', '-d', 'Ubuntu-A', '--', 'verilator', '--cc', '--exe', '--build',
            '--assert', '-DPRINTF_COND=0', '-Wno-fatal', '--unroll-count', '1024',
            '--unroll-stmts', '100000', '-j', '2', '--top-module', 'vision_native_sim',
            '--Mdir', OBJ, '-CFLAGS', '-std=c++17 -O2',
            '+incdir+' + cpu.wsl(include / 'cpu/core'), '+incdir+' + cpu.wsl(include / 'soc'),
            '-f', cpu.wsl(OUT / 'sources.f'), cpu.wsl(OUT / 'source/cpu_compare.cpp'), '-o', 'sim']
        budget = 420
    else:
        for prerequisite in ['firmware', 'build']:
            if c.read(OUT / (prerequisite + '.json'))['exit_code']:
                raise RuntimeError('build prerequisite failed')
        folder = OUT / 'normal'
        folder.mkdir(exist_ok=False)
        for p in (c.BASE / 'native_r3').rglob('*.mem'):
            target = folder / p.relative_to(c.BASE / 'native_r3')
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(p, target)
        command = ['wsl', '-d', 'Ubuntu-A', '--cd', cpu.wsl(folder), '--',
            'timeout', '--signal=TERM', '--kill-after=5s', '2700s', OBJ + '/sim',
            cpu.wsl(c.BASE.parent / 'vision_graph_r1/graph_fixtures_v2'),
            '/mnt/a/PDS-D750-c10-golden-inputs-20261028/sim/deps/workload', '0',
            cpu.wsl(OUT / 'firmware/image/freertos_demo.app.bin')]
        budget = 2720
    result = c.step(OUT if stage != 'execute' else folder, stage, command, budget)
    if stage == 'execute':
        log = (folder / 'execute.log').read_text(errors='replace')
        result.update(status='PASS_REAL_CPU_VIDEO_GRAPH74_OSD' if result['exit_code'] == 0 and
            'VIDEO_CPU_NPU_OSD_PASS' in log else 'FAIL_SEE_FIRST_CAUSE', scope=m['scope'],
            source_sha256=m['source_sha256'], firmware_sha256=c.sha(OUT / 'firmware/image/freertos_demo.app.bin'),
            markers=[v for v in log.splitlines() if v.startswith(('VIDEO_', 'CLOSURE_DYNAMIC_', 'NATIVE_FAIL'))])
        c.write(c.REPO / 'evidence/C10_VIDEO_DDR_20261031/CPU_JOINT.json', result)
    c.write(OUT / (stage + '.json'), result)
    print(result['status'], result.get('seconds'), flush=True)
    if result['exit_code'] or result['status'].startswith('FAIL'):
        raise RuntimeError('preserve first cause, no blind retry')
    rc.check_locked()


def collect():
    p = c.REPO / 'evidence/C10_VIDEO_DDR_20261031/CPU_JOINT.json'
    row = c.read(p)
    if row['status'] != 'PASS_REAL_CPU_VIDEO_GRAPH74_OSD':
        raise RuntimeError('joint run did not pass')
    log = OUT / 'normal/execute.log'
    if c.sha(log) != row['log_sha256']:
        raise RuntimeError('executed log changed')
    for path, digest in row['source_sha256'].items():
        if c.sha(path) != digest:
            raise RuntimeError('executed source changed: ' + path)
    final = [v for v in row['markers'] if v.startswith('VIDEO_CPU_NPU_OSD_PASS ')]
    records, overlays = [], []
    if len(final) != 1:
        raise RuntimeError('ambiguous joint completion')
    counters = {k: int(v) for k, v in re.findall(r'(\w+)=(\d+)', final[0])}
    if counters['frames'] != 3 or counters['ops'] != 222 or counters['conv'] != 189:
        raise RuntimeError('incomplete graph coverage')
    for marker in row['markers']:
        if marker.startswith('CLOSURE_DYNAMIC_CPU_RECORDS '):
            words = [int(v, 16) for v in marker.split('words=')[1].split(',') if v]
            if len(words) != 4 + 6 * words[0]:
                raise RuntimeError('actual CPU detection record incomplete')
            records.append({'count': words[0], 'candidates': words[1], 'checksum': words[2],
                            'nms_signature': words[3], 'detection_words': words[4:]})
        elif marker.startswith('VIDEO_CPU_OSD_FRAME_PASS '):
            overlays.append({k: int(v) for k, v in re.findall(r'(\w+)=(\d+)', marker)})
    if len(records) != 3 or len(overlays) != 3 or records[0]['count'] != 4 or records[2]['count'] != 0:
        raise RuntimeError('incomplete CPU/OSD three-frame result')
    workload = Path('A:/PDS-D750-c10-golden-inputs-20261028/sim/deps/workload')
    inputs = {str(workload / name): c.sha(workload / name) for name in
        ['connected_model.hex', 'connected_reference.bin', 'full_raw_int32.bin', 'full_quant_reference.bin', 'connected_post_reference.json']}
    old = OUT.parent / 'cpu_joint_r1'
    row.update(counters=counters, cpu_actual_records=records, actual_osd_pixel_checks=overlays,
        workload_sha256=inputs, source_and_input_hashes_rechecked=True,
        simulator_binary_sha256=subprocess.check_output(['wsl', '-d', 'Ubuntu-A', '--', 'sha256sum', OBJ + '/sim'], stderr=subprocess.PIPE).decode().split()[0],
        verilator=subprocess.check_output(['wsl', '-d', 'Ubuntu-A', '--', 'verilator', '--version'], stderr=subprocess.PIPE).decode().strip(),
        first_failure={'cause': 'Testbench enabled W0 but left non-packet1920x1080 defaults; corrected only to production1280x720 packet parameters. No AXI shape assertion relaxed.',
                       'log': str(old / 'normal/execute.log'), 'log_sha256': c.sha(old / 'normal/execute.log'),
                       'source_manifest': str(old / 'PREPARED.json'), 'source_manifest_sha256': c.sha(old / 'PREPARED.json')})
    c.write(p, row)
    rc.check_locked()
    print('COLLECTED_ACTUAL_CPU_POST_AND_OSD', [v['count'] for v in records])


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('stage', choices=['prepare', 'firmware', 'build', 'execute', 'collect'])
    a = p.parse_args()
    if a.stage == 'prepare':
        prepare()
    elif a.stage == 'collect':
        collect()
    else:
        run(a.stage)
