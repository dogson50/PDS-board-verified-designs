"""One isolated RC2 passive diagnostic implementation. No board entry point."""
import argparse
import copy
import importlib.util
import re
import shutil
import subprocess
import xml.etree.ElementTree as ET
from pathlib import Path

import hdmi_centered as h
import video_diag as d

c, rc = h.c, h.rc
SOURCE = d.FROZEN
TEST = d.BASE / 'video_diag_r10'
OUT = d.BASE / 'rc2_video_diag_r1'
EVIDENCE = d.REPO / 'evidence/C10_RC2_VIDEO_CONVERGENCE_20261102'


def configure():
    h.OUT, h.EVIDENCE = OUT, EVIDENCE
    h.configure()


def map_constraints():
    h.map_constraints()
    from scf_generate import primitives
    row=c.read(OUT/'RESULT.json')
    leaf=primitives(Path(row['vm']['path']))
    def regs(prefix, stem, bit=None):
        values=[p for p,k in leaf if k.startswith('GTP_DFF') and p.startswith(prefix+'/')
                and '/' not in p[len(prefix)+1:] and re.match(re.escape(stem)+r'(?:\[|_vname$|$)',p.rsplit('/',1)[1])]
        if bit is not None:values=[p for p in values if p.endswith('['+str(bit)+']')]
        return [p[:-6] if p.endswith('_vname') else p for p in values]
    lines=[];groups=[]
    def add(label,src,dst,cell_destination=False):
        if not src or not dst:raise RuntimeError('empty diagnostic CDC boundary: '+label)
        a='[get_cells {'+' '.join(src)+'}]'
        z='[get_cells {'+' '.join(dst)+'}]' if cell_destination else '[get_pins {'+' '.join(p+'/D' for p in dst)+'}]'
        lines.extend(['set_max_delay -datapath_only 8.0 -from '+a+' -to '+z,
                      'set_false_path -hold -from '+a+' -to '+z])
        groups.append(dict(boundary=label,sources=src,destinations=dst,bound_ns=8.0,
            contract='Observer-only2FF request/ACK or bank held until next request; ACK2FF plus settle before any read. Async hold exemption only, bounded data delay.'))
    prefix='u_video_diag'
    for bit,bank in enumerate(['rx_bank','parser_bank','ui_bank','pixel_bank']):
        add(prefix+'/'+bank+'/request',regs(prefix,'request'),regs(prefix+'/'+bank,'request_sync',0))
        add(prefix+'/'+bank+'/ack',regs(prefix+'/'+bank,'ack'),regs(prefix,'ack_meta',bit))
    held=[p[:-6] if p.endswith('_vname') else p for p,k in leaf
          if k.startswith('GTP_DFF') and p.startswith(prefix+'/') and '/held[' in p]
    response='g_npu.u_npu_endpoint/control_cdc/u_rrsp/u_fifo'
    ram=[p for p,k in leaf if p.startswith(response+'/mem') and k.startswith(('GTP_RAM','GTP_DRM'))]
    add(prefix+'/held_to_mmio_response',held,ram,True)
    path=OUT/'constraints/exact_synth.scf'
    d.write(path,rc.rtl_text(path)+'\n# Passive diagnostic proven handshake/data ownership.\n'+'\n'.join(lines)+'\n')
    d.write(OUT/'constraints/diag_boundary.fdc','\n'.join(lines)+'\n')
    mapped=c.read(EVIDENCE/'MAP_CONSTRAINTS.json')
    mapped['groups']+=groups;mapped['constraint_count']+=len(lines);mapped['sha256']=c.sha(path)
    c.write(EVIDENCE/'MAP_CONSTRAINTS.json',mapped)
    c.write(EVIDENCE/'DIAG_MAP.json',dict(groups=groups,source_vm_sha256=row['vm']['sha256']))
    print('DIAG_CDC_BOUNDARIES_MAPPED',len(groups),len(held),len(ram),flush=True)


def prepare():
    h.rc2.no_other_heavy()
    test = c.read(TEST / 'RESULT.json')
    if test['status'] != 'PASS_DIRECTED_DIAGNOSTICS_NOT_BOARD_ROOTCAUSE' or not test['frozen_unchanged']:
        raise RuntimeError('extended boundary test not qualified')
    overlay = c.read(TEST / 'OVERLAY.json')
    for path, digest in overlay['locked'].items():
        if c.sha(path) != digest:
            raise RuntimeError('frozen candidate changed: ' + path)
    OUT.mkdir(exist_ok=False)
    manifest = copy.deepcopy(c.read(SOURCE / 'MANIFEST.json'))
    changed = set(overlay['edits'])
    copied = set()
    for group in ['inputs', 'rom_inputs', 'headers', 'firmware']:
        for item in manifest[group]:
            origin = Path(item['path'])
            target = OUT / origin.relative_to(SOURCE)
            target.parent.mkdir(parents=True, exist_ok=True)
            chosen = TEST / 'source' / origin.name if origin.name in changed else origin
            if target not in copied:
                if origin.suffix in ['.v', '.sv', '.fdc', '.scf', '.vh']:
                    d.write(target, rc.rtl_text(chosen).replace(SOURCE.as_posix(), OUT.as_posix()))
                else:
                    shutil.copy2(chosen, target)
                copied.add(target)
            item.update(path=str(target), sha256=c.sha(target), diag_origin=str(chosen), origin_sha256=c.sha(chosen))
    observer = OUT / 'source/vision_video_diag.sv'
    shutil.copy2(TEST / 'source/vision_video_diag.sv', observer)
    manifest['inputs'].append(dict(kind='design', path=str(observer), sha256=c.sha(observer)))
    script = rc.rtl_text(SOURCE / 'synth.tcl').replace(SOURCE.as_posix(), OUT.as_posix())
    at = script.index('add_constraint ')
    script = script[:at] + 'add_design {' + observer.as_posix() + '} -library work\n' + script[at:]
    # Six minutes compile plus eighteen minutes synthesis, with native stop_flow.
    script = script.replace('-timeout 24', '-timeout 18')
    d.write(OUT / 'synth.tcl', script)
    manifest.update(protected=dict(manifest['protected'], **overlay['locked']),
        baseline_resources=c.read(SOURCE / 'RESULT.json')['resources'],
        source_commit=subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=d.REPO, text=True).strip(),
        synthesis_script_sha256=c.sha(OUT / 'synth.tcl'),
        diagnostic_test=dict(path=str(TEST / 'RESULT.json'), sha256=c.sha(TEST / 'RESULT.json'),
                             scope='ModelSim1280x10 full-width/FIFO/bursts,1400B CAM0,FCS,20us packet period; not physicalPHY'),
        functional_delta='Passive observer and four debug glue files only; video datapath and HDMI inversion unchanged',
        physical_qualification='NOT_INHERITED_FROM_FROZEN_RC2',
        budgets=dict(synth_minutes=24, place_minutes=15, route_minutes=30, hold_minutes=15,
                     no_progress_minutes=10, lut_max=64000, ff_max=54000, drm_max=260, apm_max=156))
    for name in ['snapshot.bin', 'snapshot.elf', 'video_diag_snapshot.c']:
        dest = OUT / 'firmware' / name
        shutil.copy2(TEST / name, dest)
        manifest['firmware'].append(dict(path=str(dest), sha256=c.sha(dest), bytes=dest.stat().st_size))
    c.write(OUT / 'MANIFEST.json', manifest)
    c.write(EVIDENCE / 'MANIFEST.json', manifest)
    configure()
    rc.check_locked()
    rc.persist(dict(status='PREPARED', stages={}, manifest_sha256=c.sha(OUT / 'MANIFEST.json'),
                    board='NOT_RUN_NEW_CONFIGURATION_AUTHORIZATION_REQUIRED'))
    print('DIAGNOSTIC_IMPLEMENTATION_PREPARED', flush=True)


def synth():
    h.rc2.no_other_heavy()
    m = rc.check_locked()
    row = c.read(OUT / 'RESULT.json')
    if row['status'] != 'PREPARED' or 'synth' in row['stages']:
        raise RuntimeError('no repeated synthesis')
    if c.sha(TEST / 'RESULT.json') != m['diagnostic_test']['sha256']:
        raise RuntimeError('test evidence changed')
    row['status'] = 'RUNNING_SYNTH'
    rc.persist(row)
    result = c.step(OUT, 'synthesis', [c.PDS, '-file', OUT / 'synth.tcl'], 1500)
    log = rc.rtl_text(OUT / 'synthesis.log')
    valid = not result['exit_code'] and rc.imp.states(rc.PROJECT).get('Synthesize') == 'OK'
    valid = valid and 'UNIFIED_RC_SYNTH_COMPLETE' in log and not re.search(r'(?m)^E:', log)
    row['stages']['synth'] = result
    row['status'] = 'PASS_SYNTH_PENDING_INIT' if valid else 'FAIL_SYNTH'
    if valid:
        spec = importlib.util.spec_from_file_location('diag_resources', d.REPO / 'experiments/vision_native/run.py')
        native = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(native)
        row['resources'] = native.resource_values(log)
        row['deltas'] = {k: v-m['baseline_resources'][k] for k,v in row['resources'].items()}
        for ext in ['vm', 'adf', 'snr']:
            path = OUT / ('prj_tasks/syn_1/synthesize/' + c.TOP + ('' if ext=='snr' else '_syn') + '.' + ext)
            row[ext] = dict(path=str(path), sha256=c.sha(path), bytes=path.stat().st_size)
    rc.persist(row)
    if not valid:
        raise RuntimeError('first synthesis failure; preserve evidence')
    image = next(v['path'] for v in m['rom_inputs'] if v['relative_path'].endswith('boot_image.memh'))
    for name, tool, args in [
        ('boot_audit', 'audit_c10_boot_init.py', ['--netlist', row['vm']['path'], '--image', image, '--check-lanes', '--out', EVIDENCE / 'BOOT_INIT.json']),
        ('synth_timing', 'summarize_c10_synthesis_timing.py', ['--report', row['snr']['path'], '--out', EVIDENCE / 'SYNTHESIS_TIMING.json'])]:
        step = c.step(OUT, name, ['py', '-3', '-X', 'utf8', d.REPO / 'tools' / tool, *args], 120)
        if step['exit_code']:
            raise RuntimeError('INIT/timing audit failed')
    limits = m['budgets']
    if any(row['resources'][key]>limits[key+'_max'] for key in ['lut','ff','drm','apm']):
        row['status']='FAIL_RESOURCE_GATE';rc.persist(row)
        raise RuntimeError('diagnostic resource growth outside declared budget')
    row['status']='PASS_SYNTH_INIT'
    rc.persist(row)
    print(row['status'], row['resources'], flush=True)


def board_firmware():
    folder=OUT/'board_package'
    folder.mkdir(exist_ok=False)
    for name in ['start.S','link.ld']:
        shutil.copy2(TEST/name,folder/name)
    for name in ['video_diag_snapshot.c','video_diag_board.c']:
        shutil.copy2(d.HERE/name,folder/name)
    def wsl(p):return '/mnt/a/'+p.as_posix().split(':/',1)[1]
    step=c.step(folder,'firmware',['wsl','-d','Ubuntu-A','--','riscv64-unknown-elf-gcc',
        '-march=rv32im_zicsr','-mabi=ilp32','-O2','-ffreestanding','-fno-builtin','-nostdlib',
        '-mno-relax','-msmall-data-limit=0','-Wl,--no-relax','-T',wsl(folder/'link.ld'),
        wsl(folder/'start.S'),wsl(folder/'video_diag_board.c'),'-lgcc','-o',wsl(folder/'video_diag.elf')],60)
    if step['exit_code']:raise RuntimeError('board firmware compilation failed')
    step=c.step(folder,'image',['wsl','-d','Ubuntu-A','--','riscv64-unknown-elf-objcopy','-O','binary',
                              wsl(folder/'video_diag.elf'),wsl(folder/'video_diag.bin')],30)
    if step['exit_code'] or (folder/'video_diag.bin').stat().st_size>=0xd000:
        raise RuntimeError('board firmware image invalid')
    import zlib
    colors=[0,0x00ffffff,0x00ff0000,0x0000ff00,0x000000ff,0x00ffff00,0x0000ffff,0x00ff00ff]
    line=b''.join(v.to_bytes(4,'little')*160 for v in colors)
    c.write(folder/'FIRMWARE.json',dict(status='BUILD_ONLY_NOT_CPU_OR_BOARD_EXECUTED',
        files={p.name:c.sha(p) for p in folder.iterdir() if p.is_file()},
        expected_frame_crc32='%08x'%(zlib.crc32(line*720)&0xffffffff),
        data_contract='Fresh FPGA reset/Boot and snapshot never access video DDR. Sender stopped and counters quiescent before single d command; first cold cached read only, no900alias or fence invalidation claim. No subsequent stimulus/readback allowed in same session.'))
    print('BOARD_FIRMWARE_BUILD_ONLY',flush=True)


def routed_constraints():
    h.rc2.routed_video_constraints()
    effective=OUT/'video_physical_export_fdc/effective.fdc'
    selected=[]
    for line in rc.rtl_text(effective).splitlines():
        match=re.fullmatch(r'#?(set_(?:max_delay|max_skew|false_path) .*?)',line)
        if match and 'u_video_diag/' in line:
            text=match.group(1)
            if text.startswith('set_false_path') and ('-hold' not in text or '-setup' in text):
                raise RuntimeError('diagnostic export changed hold-only contract')
            if not text.startswith('set_false_path') and not re.search(r'\{8\}',text):
                raise RuntimeError('diagnostic export changed8ns settling bound')
            selected.append(text)
    if len(selected)!=18:raise RuntimeError('diagnostic exported boundary count not18: '+str(len(selected)))
    target=OUT/'constraints/diag_boundary_routed.fdc'
    if target.exists():raise RuntimeError('preserve routed diagnostic constraints')
    d.write(target,'# Exact passive request/ACK and held-data contracts exported by PDS.\n'+'\n'.join(selected)+'\n')
    c.write(EVIDENCE/'ROUTED_DIAG_CONSTRAINTS.json',dict(path=str(target),sha256=c.sha(target),
        count=len(selected),export_sha256=c.sha(effective),scope='PDS name translation only; same bounded8ns/async hold semantics, no new timing relaxation'))
    print('DIAGNOSTIC_ROUTED_CONSTRAINTS_EXACT',len(selected),flush=True)


def sta(collect_only=False):
    diag=c.read(EVIDENCE/'ROUTED_DIAG_CONSTRAINTS.json')
    if c.sha(diag['path'])!=diag['sha256']:raise RuntimeError('routed diagnostic contracts changed')
    h.rc2.BASE_BOUNDARIES=h.rc2.BASE_BOUNDARIES+['diag_boundary_routed.fdc']
    h.rc2.sta(collect_only=collect_only)


def audit():
    m=rc.check_locked();row=c.read(OUT/'RESULT.json')
    if row['status']!='PASS_ROUTE_REPORTED_STA_IO_DRC_PENDING':raise RuntimeError('own routedSTA not passed')
    hdmi=c.read(EVIDENCE/'HDMI_ENDPOINT_COVERAGE.json')
    if not hdmi['status'].startswith('PASS27X4'):raise RuntimeError('HDMI endpoint coverage incomplete')
    if (m['cpu_hz'],m['npu_hz'],m['enable_npu'])!=(125000000,50000000,1):raise RuntimeError('clock/function identity')
    deltas={'colorbar2hdmi_ddr_test_125.sv','DMA4DDR_ctrl_v1.v','ethernet_video_link.sv','vision_soc_endpoint.sv','vision_video_diag.sv'}
    unchanged=[]
    for item in m['inputs']:
        path=Path(item['path'])
        if path.name in deltas:continue
        origin=Path(item['diag_origin'])
        if path.suffix in ['.v','.sv','.fdc','.scf','.vh']:
            same=rc.rtl_text(path).replace(OUT.as_posix(),SOURCE.as_posix())==rc.rtl_text(origin)
        else:same=c.sha(path)==c.sha(origin)
        if not same:raise RuntimeError('unexpected CPU/IP/constraint functional delta: '+str(path))
        unchanged.append(path.name)
    if row['route_final_unrouted_overused']!=[0,0] or len(row['pin_bindings'])!=153:
        raise RuntimeError('route/pin census incomplete')
    part=ET.parse(rc.PROJECT).find('.//part').attrib
    if part!=dict(family='Logos2',device='PG2L200H',speedgrade='-6',package='FBB676'):
        raise RuntimeError('target part mismatch')
    prt=OUT/('prj_tasks/pnr_1/place_route/'+c.TOP+'_prr_route_optimize.prt')
    def pins(path):
        result={}
        for line in rc.rtl_text(path).splitlines():
            p=line.split('|')
            if len(p)==7 and p[4]:result[p[4]]=dict(pad=p[0],bank=p[2],constrained=p[6])
        return result
    baseline=SOURCE/('prj_tasks/pnr_1/place_route/'+c.TOP+'_prr_route_optimize.prt')
    if pins(prt)!=pins(baseline) or len(pins(prt))!=153:raise RuntimeError('actual153pad/bank bindings changed')
    normalize=lambda s:re.sub(r'\[[^\]]+\.fdc','[FDC',s)
    def diagnostics(folder):
        path=folder/'prj_tasks/pnr_1/device_map/run.log'
        return [normalize(line) for line in rc.rtl_text(path).splitlines() if line.startswith('C: DeviceMap-')]
    actual,old=diagnostics(OUT),diagnostics(SOURCE)
    if len(actual)!=13 or actual!=old:raise RuntimeError('new DeviceMap diagnostic requires diagnosis')
    boot=c.read(EVIDENCE/'BOOT_INIT.json')
    if not boot['used_word_plane_match'] or c.sha(boot['netlist'])!=boot['netlist_sha256']:
        raise RuntimeError('own Boot INIT evidence differs')
    import timing
    timing_result=c.read(EVIDENCE/'TIMING.json');db=Path(timing_result['database_root'])
    coverage={}
    for corner in ['slow','fast']:
        values=[v for t in timing.tables(db/('exception_report_'+corner+'_set_max_delay_setup.db')) for v in t['rows']
                if 'u_video_diag/' in v.get('Start Point','')]
        if not values or any(float(v['Slack'])<0 for v in values):raise RuntimeError('diagnostic CDC settling bound missing/failing')
        for bank in ['rx_bank','parser_bank','ui_bank','pixel_bank']:
            if not any(bank+'/request_sync[0]/' in v['End Point'] for v in values):
                raise RuntimeError('diagnostic request first-stage coverage missing: '+bank)
            if not any(bank+'/ack/' in v['Start Point'] and '/ack_meta[' in v['End Point'] for v in values):
                raise RuntimeError('diagnostic ACK first-stage coverage missing: '+bank)
        if not any('/held[' in v['Start Point'] and '/control_cdc/u_rrsp/' in v['End Point'] for v in values):
            raise RuntimeError('diagnostic held data to actual responseRAM not reported')
        coverage[corner]=dict(paths=len(values),worst_slack_ns=min(float(v['Slack']) for v in values),reported=values)
    adf=OUT/('prj_tasks/pnr_1/place_route/'+c.TOP+'_pnr.adf')
    result=dict(status='PASS_LIMITED_DIAGNOSTIC_OFFLINE_NOT_BOARD_OR_INDEPENDENT_DRC',part=part,
        cpu_hz=m['cpu_hz'],npu_hz=m['npu_hz'],enable_npu=m['enable_npu'],
        adf=dict(path=str(adf),sha256=c.sha(adf)),pins=dict(path=str(prt),sha256=c.sha(prt),count=153),
        unchanged_design_and_constraint_files=unchanged,
        map_diagnostics=dict(count=13,disposition='Exact inherited reviewed diagnostics match frozen repairedRC2',entries=actual),
        diagnostic_cdc_coverage=coverage,independent_drc='NOT_PROVEN_NO_VERIFIED_STANDALONE_COMMAND',
        external_io='Existing board contract retained; not full PCB/externalIO signoff. Receive-onlyEthernet diagnostic; TX outputs unchangedconstant0.',
        boot_sha256=c.sha(EVIDENCE/'BOOT_INIT.json'),hdmi_coverage_sha256=c.sha(EVIDENCE/'HDMI_ENDPOINT_COVERAGE.json'))
    c.write(EVIDENCE/'OFFLINE_AUDIT.json',result)
    print('OFFLINE_DIAGNOSTIC_AUDIT_PASS',flush=True)
    return result


def bitstream(auditor=None):
    h.rc2.no_other_heavy();identity=(auditor or audit)()
    folder=OUT/'bitgen_r1';folder.mkdir(exist_ok=False)
    project=folder/'video_diag_bitgen.pds'
    tree=ET.parse(rc.PROJECT)
    for member in tree.getroot().findall('members'):
        if member.get('category') in ['design_set','cons_set','pnr_cons_set']:
            for item in member.iter('item'):
                if 'file' in item.attrib and not Path(item.attrib['file']).is_absolute():
                    item.set('file',(OUT/item.attrib['file']).as_posix())
    for option in tree.iter('option'):
        if option.get('name')=='include_path':
            for item in option.iter('item'):
                if not Path(item.attrib['value']).is_absolute():item.set('value',(OUT/item.attrib['value']).as_posix())
    tree.write(project,encoding='utf-8',xml_declaration=True)
    adf=folder/(c.TOP+'_pnr.adf');shutil.copy2(identity['adf']['path'],adf)
    if c.sha(adf)!=identity['adf']['sha256']:raise RuntimeError('bitgen ADF copy mismatch')
    script=folder/'generate.tcl'
    d.write(script,'open_project {'+project.as_posix()+'}\nset_option max_threads 4\n'
        'set code [catch {gen_bit_stream -of_flow pnr_1 -input_db_file {'+adf.as_posix()+'} '
        '-create_bit_file TRUE -write_drm_data TRUE -disable_cyclic_redundancy_checking FALSE} message]\n'
        'puts "DIAG_BITGEN code=$code message=$message"\nif {$code} {exit 1}\nputs "DIAG_BITGEN_COMPLETE"\nexit 0\n')
    step=c.step(folder,'generate',[c.PDS,'-file',script],600)
    log=rc.rtl_text(folder/'generate.log');bits=list(folder.rglob('*.sbit'))
    valid=not step['exit_code'] and len(bits)==1 and 'Generating Programming File done.' in log and 'DIAG_BITGEN_COMPLETE' in log
    valid=valid and not re.search(r'(?m)^[EC]:',log) and not re.search(r'Process "(?:Compile|Synthesize|Device Map|Place|Route)" started',log)
    result=dict(status='PASS_LOCAL_DIAGNOSTIC_SRAM_BITSTREAM_NOT_BOARD' if valid else 'FAIL_BITGEN',step=step,
        input_adf_sha256=c.sha(adf),bitstreams=[dict(path=str(p),sha256=c.sha(p),bytes=p.stat().st_size) for p in bits])
    c.write(EVIDENCE/'BITSTREAM.json',result);rc.check_locked()
    if not valid:raise RuntimeError('first bitgen failure; preserve log, no blind retry')
    print(result['status'],result['bitstreams'][0]['sha256'],flush=True)


def package(auditor=None):
    import ast
    (auditor or audit)()
    bits=c.read(EVIDENCE/'BITSTREAM.json')
    if bits['status']!='PASS_LOCAL_DIAGNOSTIC_SRAM_BITSTREAM_NOT_BOARD':raise RuntimeError('bitgen not qualified')
    folder=OUT/'board_package';fw=c.read(folder/'FIRMWARE.json')
    if c.sha(folder/'video_diag.bin')!=fw['files']['video_diag.bin']:raise RuntimeError('board firmware changed')
    for name in ['video_diag_board_run.py','video_diag_decode.py']:
        target=folder/name
        if target.exists():raise RuntimeError('preserve prepared package')
        shutil.copy2(d.HERE/name,target)
    bit=bits['bitstreams'][0]
    if c.sha(bit['path'])!=bit['sha256']:raise RuntimeError('generated bitstream changed')
    shutil.copy2(bit['path'],folder/'rc2_video_diag.sbit')
    old=d.BASE/'rc2_offline_delivery_20261102/first_board_package'
    rollback=old/'rc2/rc2_hdmi_centered.sbit'
    if c.sha(rollback)!='fae3063ecb407b2506f81bfc4a14d926e47ea81f7bf50267abf94125822c2b3d':
        raise RuntimeError('frozen rollback differs')
    shutil.copy2(rollback,folder/'rollback_prior_rc2.sbit')
    d.write(folder/'RUNBOOK_CN.md',
        '# RC2视频诊断单次实板入口\n\n'
        '当前未获新镜像配置授权，默认precheck无硬件操作。获准后才在肖俊电脑独立新目录运行。\n\n'
        '1. 离线：`python video_diag_board_run.py precheck`。所有文件SHA、语法和同源物理门禁必须通过。\n'
        '2. 获准：`python video_diag_board_run.py run --authorize-volatile --output C:/Users/xj_desktop/rc2_video_diag_board_20261102_r1`。\n'
        '3. 全程持原真实字节锁，先排除占板程序并独占COM7；唯一PG2L200H、易失SRAM配置/DONE后运行诊断固件，不再跑基础健康测试。\n'
        '4. 有界等待真实PHY初始化/链路/延时回读和HDMI初始化就绪；核对原NIC及静态ARP后仅发1帧1280x720彩条，Frame ID=0、1317包、1400B载荷、20us包周期。保留全部启动快照和就绪前/后/静止三快照，确认无继续写入后执行一次冷DDR只读扫描。\n'
        '5. 数据PASS要求：1317解析包、921600像素、1440块、115200native、7200AW/B、1clean commit、零错误/abort、完整R0及相同Frame sequence；对应buffer921600像素全对、CRC1a0dabc3。计数PASS仍需显示器真实八色条纹观察，不算最终视频PASS。\n'
        '6. 扫描/配置/UART/超时/身份/占用异常即停，不重试、不自动回滚、不写Flash/SD。完整日志保存在新output。若数据链FAIL保留首个错误计数及DDR首错。\n'
        '7. 结束保留诊断SRAM态，关闭自己的串口/配置服务并释放字节锁；原RC2回滚文件为rollback_prior_rc2.sbit（fae3063e...），只有另获许可才执行回滚。\n\n'
        '范围：纯网络视频诊断；CPU首次冷读静止视频缓冲，不声明生产Cache一致性或0x900别名，不启动NPU/SD/Camera/face任务。独立DRC/完整外部I/O签核未因此升级。\n')
    files=[]
    for p in sorted(folder.iterdir()):
        if p.is_file():
            if p.suffix=='.py':ast.parse(p.read_text(encoding='utf-8-sig'))
            files.append(dict(path=p.name,sha256=c.sha(p),bytes=p.stat().st_size))
    qualified={str(p.relative_to(old)).replace('\\','/'):c.sha(p) for p in old.rglob('*.py')}
    board_link=d.REPO/'designs/v0.6.0-d750-175-camera-touch-integration/host/board_link_v06.py'
    c.write(folder/'PACKAGE.json',dict(status='PASS_OFFLINE_READY_REQUEST_CONFIGURATION',
        cpu_hz=125000000,npu_hz=50000000,bitstream_sha256=bit['sha256'],
        adf_sha256=bits['input_adf_sha256'],expected_frame_crc32=fw['expected_frame_crc32'],
        qualified_runtime=qualified,board_link_sha256=c.sha(board_link),files=files,configuration_authorized=False))
    step=c.step(folder,'precheck',['py','-3',folder/'video_diag_board_run.py','precheck'],30)
    if step['exit_code']:raise RuntimeError('offline package precheck failed')
    safety=c.step(folder,'authorization_negative',['py','-3',folder/'video_diag_board_run.py','run'],30)
    if safety['exit_code']!=1 or 'authorization required' not in rc.rtl_text(folder/'authorization_negative.log'):
        raise RuntimeError('missing-authorization did not stop before hardware runtime')
    c.write(EVIDENCE/'BOARD_PACKAGE.json',dict(status='PASS_OFFLINE_PACKAGE_NO_BOARD_ACTION',path=str(folder),
        manifest_sha256=c.sha(folder/'PACKAGE.json'),precheck=step,authorization_negative=safety,
        bitstream_sha256=bit['sha256'],firmware_sha256=c.sha(folder/'video_diag.bin'),
        programming_authorized=False))
    print('BOARD_PACKAGE_OFFLINE_READY_NO_BOARD_ACTION',flush=True)


def freeze_route():
    row=c.read(OUT/'RESULT.json')
    if row['status'] not in ['PASS_ROUTE','RUNNING_ROUTE_OPTIMIZE','PASS_ROUTE_OPTIMIZE']:
        raise RuntimeError('route milestone is not the current unoptimized database')
    path=OUT/('prj_tasks/pnr_1/place_route/'+c.TOP+'_route.adf')
    expected=next(v['sha256'] for v in row['artifacts'] if Path(v['path'])==path)
    if c.sha(path)!=expected:raise RuntimeError('original route ADF already changed; never archive as old state')
    dest=OUT/'milestones/route_pre_hold.adf';dest.parent.mkdir(exist_ok=True)
    if dest.exists():raise RuntimeError('preserve archived route milestone')
    shutil.copy2(path,dest)
    if c.sha(dest)!=expected or c.sha(path)!=expected:raise RuntimeError('route archival race; snapshot invalid')
    c.write(EVIDENCE/'ROUTE_MILESTONE.json',dict(path=str(dest),sha256=expected,scope='Own diagnostic candidate before hold optimization; frozenRC2 untouched'))
    print('ROUTE_MILESTONE_ARCHIVED',flush=True)


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=['prepare','synth','map','board_firmware','audit','bitstream','package','freeze_route','dev_map','place','route','route_optimize',
                                         'phase_mapping','export','routed_constraints','sta','collect_sta','hdmi_coverage'])
    action=parser.parse_args().action
    if action=='prepare':
        prepare();return
    configure()
    if action=='synth':synth()
    elif action=='board_firmware':board_firmware()
    elif action=='audit':audit()
    elif action=='bitstream':bitstream()
    elif action=='package':package()
    elif action=='freeze_route':freeze_route()
    elif action=='map':map_constraints()
    elif action in ['dev_map','place','route','route_optimize']:rc.physical(action)
    elif action=='export':h.rc2.export_video_physical(repair_format=True)
    elif action=='routed_constraints':routed_constraints()
    elif action in ['sta','collect_sta']:sta(collect_only=action=='collect_sta')
    else:getattr(h, action)()


if __name__=='__main__':main()
