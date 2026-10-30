"""Reference-Golden frame then zero-camera metamorphic frame on the same CPU/RTL."""
import argparse
from pathlib import Path
import re
import subprocess

import cpu
import native_rearm as nr
import run as c


OUT = c.OUT / 'dynamic_frames_r1'
BIN = nr.OBJ + '/sim_dynamic_frames'


def prepare():
    qualified = c.read(c.EVIDENCE / 'NATIVE_REARM_CPU.json')
    if qualified['status'] != 'PASS_REAL_CPU_TWO_FRAME_SIM_ONLY':
        raise RuntimeError('same-input native lifecycle not qualified')
    manifest = c.read(nr.OUT / 'PREPARED.json')
    for path, digest in manifest['source_sha256'].items():
        if c.sha(path) != digest:
            raise RuntimeError('qualified native rearm source changed')
    OUT.mkdir(exist_ok=False)
    firmware = OUT / 'firmware'
    firmware.mkdir()
    service = (nr.OUT / 'firmware/npu_service.c').read_text()
    service = cpu.replace(service, 'if(soc_npu_execute(C10_RUN_MODE,&soc_npu_result)!=0) break;',
        '''if(soc_npu_execute(frame ? INFERENCE_RUN : GOLDEN_TEST,&soc_npu_result)!=0) break;
        /* Report the actual result copied by CPU from the post MMIO window. */
        npu_write(0x0f0,UINT32_C(0x93000000)|frame);
        npu_write(0x0f4,soc_npu_result.count);
        npu_write(0x0f4,soc_npu_result.candidates);
        npu_write(0x0f4,soc_npu_result.checksum);
        npu_write(0x0f4,soc_npu_result.nms_signature);
        for(unsigned i=0;i<soc_npu_result.count;++i) {
            const struct c10_detection *d=&soc_npu_result.detections[i];
            npu_write(0x0f4,(uint32_t)d->x1);npu_write(0x0f4,(uint32_t)d->y1);
            npu_write(0x0f4,(uint32_t)d->x2);npu_write(0x0f4,(uint32_t)d->y2);
            npu_write(0x0f4,(d->class_id<<16)|d->score_q16);
            npu_write(0x0f4,d->anchor);
        }
        npu_write(0x0f0,UINT32_C(0x94000000)|frame);''')
    (firmware / 'npu_service.c').write_text(service)
    build = (nr.OUT / 'firmware/build.sh').read_text()
    build = cpu.replace(build, cpu.wsl(nr.OUT / 'firmware/npu_service.c'), cpu.wsl(firmware / 'npu_service.c'))
    (firmware / 'build.sh').write_bytes(build.replace('\r\n', '\n').encode())
    host = (nr.OUT / 'source/cpu_compare.cpp').read_text()
    host = cpu.replace(host, 'uint32_t weights_crc=0,camera_crc=0;',
        'uint32_t weights_crc=0,camera_crc=0,first_output_crc=0;bool reporting=false;unsigned reported=0;std::vector<unsigned> records[2];')
    host = cpu.replace(host, 'check(!std::memcmp(mem.data()+0x400000,gold.data(),6553600),',
        'check(frames>0||!std::memcmp(mem.data()+0x400000,gold.data(),6553600),')
    host = cpu.replace(host, 'check(!std::memcmp(mem.data()+0x2400000,resize.data(),resize.size()),',
        'check(frames>0||!std::memcmp(mem.data()+0x2400000,resize.data(),resize.size()),')
    host = cpu.replace(host, 'check(p[i]==(tile?gold[a-0x400000]:resize[a-0x2400000]),',
        'check(frames>0||p[i]==(tile?gold[a-0x400000]:resize[a-0x2400000]),')
    host = cpu.replace(host, 'check(p[i]==gold[o.gold+a-o.dst],', 'check(frames>0||p[i]==gold[o.gold+a-o.dst],')
    host = cpu.replace(host, 'check(!std::memcmp(d.obs_raw.data(),', 'check(frames>0||(!std::memcmp(d.obs_raw.data(),')
    host = cpu.replace(host, 'gold.data()+o.gold+off,16),"RAW_QUANT_ACT', 'gold.data()+o.gold+off,16)),"RAW_QUANT_ACT')
    host = cpu.replace(host, 'check(crc(mem.data()+o.dst,o.bytes)==crc(gold.data()+o.gold,o.bytes),',
        'check(frames>0||crc(mem.data()+o.dst,o.bytes)==crc(gold.data()+o.gold,o.bytes),')
    host = cpu.replace(host, 'if(v==0x600dcafe){', 'if(v==0x600dcafe||v==0x600d1fce){\n     check((frames==0&&v==0x600dcafe)||(frames==1&&v==0x600d1fce),"Golden/inference qualification marker");')
    start = host.index('     if(frames==2){')
    end = host.index('\n    }\n    if((v&0xff000000)==0x92000000)', start)
    host = host[:start] + '''     if(frames==1)first_output_crc=crc(mem.data()+ops[73].dst,ops[73].bytes);
     else check(crc(mem.data()+ops[73].dst,ops[73].bytes)!=first_output_crc,"zero input final tensor did not change");''' + host[end:]
    # Result completion is after the CPU emitted every actual detection word,
    # not at the hardware-complete marker preceding the software result copy.
    anchor = '    if((v&0xff000000)==0x92000000){'
    host = cpu.replace(host, anchor, '''    if((v&0xff000000)==0x93000000){
     check(!reporting&&(v&255)==reported&&frames==reported+1,"CPU result ownership");reporting=true;
    }
    if((v&0xff000000)==0x94000000){
     check(reporting&&(v&255)==reported,"CPU result stream end");reporting=false;
     const auto&r=records[reported];check(r.size()>=4&&r[0]<=64&&r.size()==4+6*r[0],"CPU actual detection word count");
     if(reported==0)check(r[0]==4,"reference CPU result count");
     std::cout<<"CLOSURE_DYNAMIC_CPU_RECORDS frame="<<reported<<" count="<<r[0]<<" candidates="<<r[1]<<" checksum="<<r[2]<<" signature="<<r[3]<<" words=";
     for(auto v:r)std::cout<<std::hex<<v<<",";std::cout<<std::dec<<std::endl;
     ++reported;
     if(reported==2){
      check(records[0]!=records[1]&&rearm_markers==1&&irq_acks>=148&&ticks>0,"dynamic result/IRQ coverage");
      std::cout<<"CLOSURE_DYNAMIC_TWO_FRAME_PASS frames=2 ops=148 conv=126 reference_detections="<<records[0][0]<<" zero_detections="<<records[1][0]<<" independent_zero_golden=0 static_reload=0 rearm=1 CPU_cycles="<<ui<<" NPU_cycles="<<npu<<" AR="<<ar<<" AW="<<aw<<" B="<<br<<" IRQ_EOI="<<irq_acks<<std::endl;done=true;
     }
    }
''' + anchor)
    host = cpu.replace(host, '   if(d.wr_addr_i==0xf0){',
        '   if(d.wr_addr_i==0xf4&&reporting)records[reported].push_back(d.wr_data_i);\n   if(d.wr_addr_i==0xf0){')
    host = cpu.replace(host, '     prechecked=false;preseen.assign(preseen.size(),0);',
        '''     check(reported==1&&!reporting,"new frame before CPU results retained");
     std::memset(mem.data()+0x2800000,0,2764800);
     camera_crc=crc(mem.data()+0x2800000,2764800);
     prechecked=false;preseen.assign(preseen.size(),0);''')
    host = host.replace('CLOSURE_CPU_REARM_FRAME_PASS', 'CLOSURE_DYNAMIC_COMPUTE_FRAME_DONE')
    (OUT / 'cpu_compare.cpp').write_text(host)
    archive = nr.OBJ + '/Vvision_native_sim__ALL.a'
    archive_sha = subprocess.check_output(['wsl', '-d', 'Ubuntu-A', '--', 'sha256sum', archive], stderr=subprocess.PIPE).decode().split()[0]
    c.write(OUT / 'PREPARED.json', {
        'status': 'PREPARED_NOT_PASS', 'rtl_manifest': str(nr.OUT / 'PREPARED.json'),
        'rtl_manifest_sha256': c.sha(nr.OUT / 'PREPARED.json'),
        'source_sha256': {str(p): c.sha(p) for p in [OUT / 'cpu_compare.cpp', firmware / 'npu_service.c', firmware / 'build.sh']},
        'archive': archive, 'archive_sha256': archive_sha,
        'scope': 'SIM_ONLY static model, real D750/Cache/FreeRTOS, native shared DMA and DDR model; reference frame full original Golden, zero raw Camera frame METAMORPHIC ONLY, all protocol/ownership/coverage assertions retained. No independent zero numeric Golden, real Camera, SD same-run, routed rearm or BOARD.'})


def run(stage):
    m = c.read(OUT / 'PREPARED.json')
    if c.sha(m['rtl_manifest']) != m['rtl_manifest_sha256']:
        raise RuntimeError('qualified rearm manifest changed')
    for path, digest in m['source_sha256'].items():
        if c.sha(path) != digest:
            raise RuntimeError('dynamic test source changed')
    if (OUT / (stage + '.json')).exists():
        raise RuntimeError('single bounded stage only; preserve first result')
    if stage == 'firmware':
        result = c.step(OUT, stage, ['wsl', '-d', 'Ubuntu-A', '--', 'env',
            'C10_FIRMWARE_OUT=' + cpu.wsl(OUT / 'firmware/image'), 'C10_RUN_MODE=GOLDEN_TEST',
            'C10_SIM_ONLY_PRELOADED=1', 'bash', cpu.wsl(OUT / 'firmware/build.sh')], 120)
    elif stage == 'link':
        digest = subprocess.check_output(['wsl', '-d', 'Ubuntu-A', '--', 'sha256sum', m['archive']], stderr=subprocess.PIPE).decode().split()[0]
        if digest != m['archive_sha256']:
            raise RuntimeError('compiled RTL archive changed')
        result = c.step(OUT, stage, ['wsl', '-d', 'Ubuntu-A', '--', 'g++', '-std=c++17', '-O2',
            '-I' + nr.OBJ, '-I/usr/share/verilator/include', '-I/usr/share/verilator/include/vltstd',
            cpu.wsl(OUT / 'cpu_compare.cpp'), m['archive'], nr.OBJ + '/verilated.o',
            nr.OBJ + '/verilated_threads.o', '-pthread', '-latomic', '-o', BIN], 90)
    else:
        from implementation import no_other_heavy
        no_other_heavy()
        if any(c.read(OUT / (name + '.json'))['exit_code'] for name in ['firmware', 'link']):
            raise RuntimeError('dynamic build prerequisites')
        folder = OUT / 'normal'
        folder.mkdir(exist_ok=False)
        import shutil
        for p in (c.BASE / 'native_r3').rglob('*.mem'):
            q = folder / p.relative_to(c.BASE / 'native_r3')
            q.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(p, q)
        result = c.step(folder, stage, ['wsl', '-d', 'Ubuntu-A', '--cd', cpu.wsl(folder), '--',
            'timeout', '--signal=TERM', '--kill-after=5s', '1350s', BIN,
            cpu.wsl(c.BASE.parent / 'vision_graph_r1/graph_fixtures_v2'),
            '/mnt/a/PDS-D750-c10-golden-inputs-20261028/sim/deps/workload', '0',
            cpu.wsl(OUT / 'firmware/image/freertos_demo.app.bin')], 1370)
        text = (folder / 'execute.log').read_text(errors='replace')
        result['status'] = 'PASS_REAL_CPU_DYNAMIC_TWO_FRAME_METAMORPHIC' if result['exit_code'] == 0 and 'CLOSURE_DYNAMIC_TWO_FRAME_PASS' in text else 'FAIL_DYNAMIC_SEE_FIRST_CAUSE'
        result['scope'] = m['scope']
        result['prepared_manifest'] = {'path': str(OUT / 'PREPARED.json'), 'sha256': c.sha(OUT / 'PREPARED.json')}
        result['log'] = str(folder / 'execute.log')
        result['markers'] = [line for line in text.splitlines() if line.startswith(('CLOSURE_DYNAMIC_', 'NATIVE_FAIL'))]
        result['firmware_sha256'] = c.sha(OUT / 'firmware/image/freertos_demo.app.bin')
        result['binary_sha256'] = subprocess.check_output(['wsl', '-d', 'Ubuntu-A', '--', 'sha256sum', BIN], stderr=subprocess.PIPE).decode().split()[0]
        c.write(c.EVIDENCE / 'DYNAMIC_TWO_FRAME.json', result)
    c.write(OUT / (stage + '.json'), result)
    print(result['status'], result.get('seconds'), flush=True)
    if result['exit_code'] or result['status'].startswith('FAIL'):
        raise RuntimeError('preserve first dynamic failure; no unbounded retry')


def collect():
    result = c.read(c.EVIDENCE / 'DYNAMIC_TWO_FRAME.json')
    if result['status'] != 'PASS_REAL_CPU_DYNAMIC_TWO_FRAME_METAMORPHIC':
        raise RuntimeError('no completed dynamic qualification')
    if c.sha(result['log']) != result['log_sha256']:
        raise RuntimeError('dynamic log changed')
    manifest = c.read(result['prepared_manifest']['path'])
    if c.sha(result['prepared_manifest']['path']) != result['prepared_manifest']['sha256']:
        raise RuntimeError('dynamic manifest changed')
    rtl = c.read(manifest['rtl_manifest'])
    if c.sha(manifest['rtl_manifest']) != manifest['rtl_manifest_sha256']:
        raise RuntimeError('rearm RTL manifest changed')
    sources = {**rtl['source_sha256'], **manifest['source_sha256']}
    for path, digest in sources.items():
        if c.sha(path) != digest:
            raise RuntimeError('qualified source changed: ' + path)
    reference = c.EVIDENCE / 'CPU_QUALIFICATION.json'
    qualification = c.read(reference)
    fixtures = qualification['workload_firmware_sha256']
    for path, record in fixtures.items():
        if c.sha(path) != record['sha256']:
            raise RuntimeError('frozen workload/firmware changed: ' + path)
    if c.sha(OUT / 'firmware/image/freertos_demo.app.bin') != result['firmware_sha256']:
        raise RuntimeError('executed firmware changed')
    records = []
    for line in result['markers']:
        if line.startswith('CLOSURE_DYNAMIC_CPU_RECORDS '):
            words = [int(v, 16) for v in line.split('words=')[1].split(',') if v]
            if len(words) != 4 + 6 * words[0]:
                raise RuntimeError('incomplete actual CPU result stream')
            records.append({'count': words[0], 'candidates': words[1],
                            'checksum': words[2], 'nms_signature': words[3],
                            'detections_words': words[4:]})
    if len(records) != 2 or records[0]['count'] != 4 or records[0]['detections_words'] == records[1]['detections_words']:
        raise RuntimeError('actual CPU detection records did not change')
    final = next(v for v in result['markers'] if v.startswith('CLOSURE_DYNAMIC_TWO_FRAME_PASS '))
    counters = {k: int(v) for k, v in re.findall(r'(\w+)=(\d+)', final)}
    if counters['ops'] != 148 or counters['conv'] != 126 or counters['AW'] != counters['B'] or counters['IRQ_EOI'] != 148:
        raise RuntimeError('incomplete dynamic final counters')
    result.update(counters=counters, cpu_actual_records=records, source_sha256=sources,
                  golden={'original': 'FULL_INDEPENDENT_RAW_QUANT_ACTIVATION_TENSORS_AND_DETECTIONS',
                          'zero': 'METAMORPHIC_ONLY_NO_INDEPENDENT_NUMERIC_GOLDEN'},
                  frozen_workload_tools_reference={'path': str(reference), 'sha256': c.sha(reference)},
                  source_and_workload_hashes_rechecked=True)
    c.write(c.EVIDENCE / 'DYNAMIC_TWO_FRAME.json', result)
    c.verify()
    print('PASS_READ_ONLY_DYNAMIC_RESULT_AND_INPUT_IDENTITIES', counters)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('stage', choices=['prepare', 'firmware', 'link', 'execute', 'collect'])
    args = parser.parse_args()
    if args.stage == 'collect':
        collect()
    else:
        prepare() if args.stage == 'prepare' else run(args.stage)
