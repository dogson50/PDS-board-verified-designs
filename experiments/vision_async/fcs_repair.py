"""Contain the observed raw/staged CRC divergence before packet publication."""
import argparse
import importlib
import json
import os
from pathlib import Path
import shutil
import sys

import run as c

PARENT=c.OUT
c.OUT=PARENT/'raw_fcs_repair_r1'
REPAIR_ROOT=c.OUT


def demo_prepare():
    c.OUT.mkdir(exist_ok=False)
    for name in ['source','firmware','host']:
        shutil.copytree(REPAIR_ROOT/name,c.OUT/name)
    source=c.OUT/'source'
    shutil.copy2(c.HERE/'rtl8211f_mdio_init.v',source)
    link=source/'ethernet_video_link.sv'
    text=link.read_text('utf-8')
    text=c.replace(text,'output wire [31:0] phy_delays,','output wire [31:0] phy_delays,\n    output wire [31:0] phy_identity,phy_link,')
    text=text.replace('phy_id1_unused','phy_id1_ref').replace('phy_id2_unused','phy_id2_ref').replace('phy_bmsr_unused','phy_bmsr_ref')
    text=c.replace(text,'    assign phy_delays = {phy_delay_tx_ref, phy_delay_rx_ref};',
        '    assign phy_delays = {phy_delay_tx_ref, phy_delay_rx_ref};\n'
        '    assign phy_identity = {phy_id1_ref,phy_id2_ref};\n'
        '    assign phy_link = {16\'d0,phy_bmsr_ref};')
    link.write_text(text,'utf-8')
    top=source/'colorbar2hdmi_ddr_test_125.sv'
    text=top.read_text('utf-8')
    text=c.replace(text,'wire [31:0] phy_status_ref, phy_delays_ref;',
        'wire [31:0] phy_status_ref, phy_delays_ref,phy_identity_ref,phy_link_ref;')
    text=c.replace(text,'.phy_found(phy_found), .phy_status(phy_status_ref), .phy_delays(phy_delays_ref),',
        '.phy_found(phy_found), .phy_status(phy_status_ref), .phy_delays(phy_delays_ref),\n'
        '        .phy_identity(phy_identity_ref),.phy_link(phy_link_ref),')
    text=c.replace(text,'.phy_status_ref(phy_status_ref),',
        '.phy_identity_ref(phy_identity_ref),.phy_link_ref(phy_link_ref),\n      .phy_status_ref(phy_status_ref),')
    top.write_text(text,'utf-8')
    diag=source/'vision_video_diag.sv'
    text=(diag if diag.exists() else c.FROZEN/diag.name).read_text('utf-8')
    text=c.replace(text,'phy_status_ref,phy_delays_ref,','phy_status_ref,phy_delays_ref,phy_identity_ref,phy_link_ref,')
    text=text.replace('32*26','32*28').replace('.S(17)','.S(19)').replace('rd_addr[7:2]<26','rd_addr[7:2]<28')
    text=c.replace(text,'.state_words({phy_delays_ref,phy_status_ref,',
        '.state_words({phy_link_ref,phy_identity_ref,phy_delays_ref,phy_status_ref,')
    text=text.replace("8'd26","8'd28")
    diag.write_text(text,'utf-8')
    fw=c.OUT/'firmware'
    shutil.copy2(c.HERE/'async_health.h',fw)
    path=fw/'npu_async.c'
    text=path.read_text('utf-8').replace('0x090f1a0bu','0x090f1c0bu')
    path.write_text('#define ASYNC_PHY_ID_REQUIRED 1\n#define ASYNC_RECOVERY_HOST_ACK 1\n'+text,'utf-8')
    path=fw/'video_diag_snapshot.c'
    path.write_text(path.read_text('utf-8').replace('0x090f1a0bu','0x090f1c0bu').replace('{11,26,15,9}','{11,28,15,9}'),'utf-8')
    c.save(c.OUT/'MANIFEST.json',dict(status='DEMO_CONTINUOUS_UNQUALIFIED',
        parent_manifest_sha256=c.sha(REPAIR_ROOT/'MANIFEST.json'),
        original_failure=str(REPAIR_ROOT/'board_acceptance_r5/board_result/RESULT.json'),
        crc_gate_unchanged=True,clocks_pe_graph_unchanged=True,board_access=False,
        changes='Model-specific E/F MDIO+full ID diagnostics;proven CRC abort recovery;existing until-stop service'))


def mdio_test(attempt):
    folder=c.OUT/('mdio_modelsim_r%d'%attempt)
    folder.mkdir(exist_ok=False)
    files=[c.HERE/'rtl8211f_mdio_init.v',c.FROZEN/'mdio_clause22_master.v',c.HERE/'tb_mdio_models.sv']
    for path in files:shutil.copy2(path,folder)
    temp=folder/'temp';temp.mkdir()
    env=dict(os.environ,TEMP=str(temp),TMP=str(temp))
    c.step(folder,'library',['A:/modletech64_2020.4/win64/vlib.exe','work'],30)
    c.step(folder,'compile',['A:/modletech64_2020.4/win64/vlog.exe','-sv']+[folder/p.name for p in files],30)
    c.step(folder,'run',['A:/modletech64_2020.4/win64/vsim.exe','-c','-onfinish','exit','tb_mdio_models',
        '-do','onerror {quit -code 1};run -all;quit -code 0'],60,env)
    assert 'MDIO_MODELS_PASS' in (folder/'run.stdout').read_text('utf-8')
    c.save(folder/'RESULT.json',dict(status='PASS_SIM_ONLY',inputs={p.name:c.sha(p) for p in files},
        scope='Real clause22 master+serial PHY model;E/F RX-ID on/off,unknown PHY,no ACK,delay mismatch;no board'))


def mdio_synth():
    folder=c.OUT/'mdio_synth_r1';folder.mkdir(exist_ok=False)
    script='create_project {%s} -project_type rtl -force -syn_tool ads -in_process\n'%(folder/'mdio.pds').as_posix()
    script+='set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676\n'
    for path in [c.OUT/'source/rtl8211f_mdio_init.v',c.FROZEN/'mdio_clause22_master.v']:
        script+='add_design {%s} -library work\n'%path.as_posix()
    script+='set_option -options {top_module rtl8211f_mdio_init top_library work verilog_standard SystemVerilog} [get_filesets design_1]\n'
    script+='launch_tasks [get_tasks syn_1] -to_action synthesize\nwait_on_tasks [get_tasks syn_1] -to_action synthesize -timeout 3\nsave_project\nexit\n'
    path=folder/'synth.tcl';path.write_text(script,'utf-8')
    c.step(folder,'pds',[c.PDS,'-file',path],240)

def prepare():
    c.OUT.mkdir(exist_ok=False)
    shutil.copytree(PARENT/'source',c.OUT/'source')
    shutil.copytree(PARENT/'firmware',c.OUT/'firmware')
    shutil.copytree(PARENT/'host',c.OUT/'host')
    source=c.OUT/'source'
    text=(c.FROZEN/'ethernet_video_link.sv').read_text('utf-8-sig')
    text=c.replace(text,'    gmii_packet_slot_cdc #(','''    wire paired_packet_good;
    gmii_fcs_pair_gate u_fcs_pair_gate (
        .clk(recovered_rx_clk),.rst_n(rst_n),.raw_good(recovered_packet_good),
        .staged_good(staged_packet_good),.packet_good(paired_packet_good)
    );
    gmii_packet_slot_cdc #(''')
    text=c.replace(text,'.rx_error(staged_error), .rx_packet_good(staged_packet_good),',
        '.rx_error(staged_error), .rx_packet_good(paired_packet_good),')
    (source/'ethernet_video_link.sv').write_text(text,'utf-8')
    shutil.copy2(c.HERE/'gmii_fcs_pair_gate.sv',source)
    shutil.copy2(c.HERE/'async_health.h',c.OUT/'firmware')
    fw=c.OUT/'firmware/npu_async.c'
    text=c.replace(fw.read_text('utf-8'),'  unsigned error=target_submit_osd();',
        '  async_rx_metrics();\n  unsigned error=target_submit_osd();')
    fw.write_text('#define ASYNC_RAW_FCS_PACKET_GATE 1\n'+text,'utf-8')
    shutil.copy2(c.HERE/'host.py',c.OUT/'host')
    c.save(c.OUT/'MANIFEST.json',dict(status='RAW_FCS_CONTAINMENT_OFFLINE_NOT_BOARD',
        parent_manifest_sha256=c.sha(PARENT/'MANIFEST.json'),
        original_failure=str(PARENT/'board_acceptance_r1/board_result/RESULT.json'),
        boundary='One recovered-clock delay aligns raw EOF decision with staged EOF;both must accept before CDC slot publish',
        clocks_pe_graph_unchanged=True,board_access=False))

def gate_test(engine,attempt):
    folder=c.OUT/('gate_'+engine+'_r%d'%attempt)
    folder.mkdir(exist_ok=False)
    names=['gmii_fcs_monitor.v','gmii_rx_stage.sv','gmii_packet_slot_cdc.sv','rst_sync.sv',
           'pc_video_udp_rx.v','pc_w0_admission.sv','DMA4DDR_ctrl_v1.v','RFIFO_VIDEO.v',
           'WFIFO_VIDEO.v','WFIFOdma_v1.v','RFIFOdma_v1.v','uiFDMA.v','sfifo.v',
           'dma_stream_packer.v','uisetvbuf.v','async_fifo_gray.sv']
    files=[]
    for name in names:
        p=(c.REPO/'designs/v0.2.0-r0-ethernet-camera-720p/project/source'/name
            if name=='rst_sync.sv' else
            c.OUT/'source'/name if (c.OUT/'source'/name).exists() else c.FROZEN/name)
        shutil.copy2(p,folder)
        files.append(folder/name)
    for name in ['gmii_fcs_pair_gate.sv','tb_fcs_cam0.sv']:
        shutil.copy2(c.HERE/name,folder)
        files.append(folder/name)
    fixture=(PARENT/'ddr_verilator_r1/video_dma_fixture.sv').read_text('utf-8')
    fixture=fixture.replace('mem[0:11059199]','mem[0:287]').replace('3686400','96')
    fixture=c.replace(fixture,'.W0_XSIZE(1280),.W0_XSTRIDE(1280),.W0_YSIZE(720)',
        '.W0_XSIZE(24),.W0_XSTRIDE(24),.W0_YSIZE(1),.W0_XDIV(3)')
    fixture=c.replace(fixture,'.ENABLE_R0(1)','.ENABLE_R0(0)')
    (folder/'video_dma_fixture.sv').write_text(fixture,'utf-8')
    files.append(folder/'video_dma_fixture.sv')
    c.save(folder/'INPUTS.json',{p.name:c.sha(p) for p in files})
    if engine=='modelsim':
        temp=folder/'temp'
        temp.mkdir()
        env=dict(os.environ,TEMP=str(temp),TMP=str(temp))
        c.step(folder,'library',['A:/modletech64_2020.4/win64/vlib.exe','work'],30)
        c.step(folder,'compile',['A:/modletech64_2020.4/win64/vlog.exe','-sv']+files,30)
        c.step(folder,'run',['A:/modletech64_2020.4/win64/vsim.exe','-c','-onfinish','exit','tb_fcs_pair_gate',
            '-do','onerror {quit -code 1};run -all;quit -code 0'],60,env)
    else:
        obj='/tmp/c10-async-fcs-gate-r%d'%attempt
        c.step(folder,'compile',['wsl','-d','Ubuntu-A','--cd',c.wsl(folder),'--','verilator',
            '--binary','--timing','-Wno-fatal','--top-module','tb_fcs_pair_gate','-j','4','--Mdir',obj]+[p.name for p in files],120)
        c.step(folder,'run',['wsl','-d','Ubuntu-A','--cd',c.wsl(folder),'--',obj+'/Vtb_fcs_pair_gate'],20)
    assert 'FCS_PAIR_GATE_PASS' in (folder/'run.stdout').read_text('utf-8',errors='replace')
    c.save(folder/'RESULT.json',dict(status='PASS_SIM_ONLY',
        summary=[line for line in (folder/'run.stdout').read_text('utf-8',errors='replace').splitlines()
                 if any(marker in line for marker in ['CRC_STREAM_CHECK','CAM0_CHECK','FCS_PAIR_GATE_PASS'])],
        scope='Real CRC/stage/gate/CDC/parser/admission/W0/DMA RTL;synthetic byte/RX_ER faults and AXI memory model;no board access'))

def health_test(attempt):
    folder=c.OUT/('health_test_r%d'%attempt)
    folder.mkdir(exist_ok=False)
    for name in ['async_health.h','test_health.cpp']:
        shutil.copy2(c.HERE/name,folder)
    for variant,flags in [('legacy',[]),('packet_gate',['-DASYNC_RAW_FCS_PACKET_GATE'])]:
        c.step(folder,'compile_'+variant,['wsl','-d','Ubuntu-A','--cd',c.wsl(folder),'--',
            'g++','-std=c++17','-O2','-Wall','-Wextra','-Werror']+flags+['test_health.cpp','-o',variant],30)
        c.step(folder,'run_'+variant,['wsl','-d','Ubuntu-A','--cd',c.wsl(folder),'--','./'+variant],10)


def diag_test(attempt):
    folder=c.OUT/('diag_modelsim_r%d'%attempt)
    folder.mkdir(exist_ok=False)
    sources=[c.REPO/'designs/v0.2.0-r0-ethernet-camera-720p/project/source/rst_sync.sv',
             c.FROZEN/'gmii_fcs_monitor.v',c.FROZEN/'gmii_rx_stage.sv',
             c.FROZEN/'vision_video_diag.sv',c.HERE/'gmii_fcs_pair_gate.sv',c.HERE/'tb_fcs_diag.sv']
    for source in sources:shutil.copy2(source,folder)
    c.save(folder/'INPUTS.json',{p.name:c.sha(p) for p in sources})
    temp=folder/'temp'
    temp.mkdir()
    env=dict(os.environ,TEMP=str(temp),TMP=str(temp))
    c.step(folder,'library',['A:/modletech64_2020.4/win64/vlib.exe','work'],30)
    c.step(folder,'compile',['A:/modletech64_2020.4/win64/vlog.exe','-sv']+[folder/p.name for p in sources],30)
    c.step(folder,'run',['A:/modletech64_2020.4/win64/vsim.exe','-c','-onfinish','exit','tb_fcs_diag',
        '-do','onerror {quit -code 1};run -all;quit -code 0'],30,env)
    lines=(folder/'run.stdout').read_text('utf-8',errors='replace').splitlines()
    assert any('FCS_DIAG_PASS' in line for line in lines)
    c.save(folder/'RESULT.json',dict(status='PASS_SIM_ONLY',
        summary=[line for line in lines if 'DIAG_CONTRACT' in line or 'FCS_DIAG_PASS' in line]))

def gate_synth():
    folder=c.OUT/'gate_synth_r1'
    folder.mkdir(exist_ok=False)
    source=c.OUT/'source/gmii_fcs_pair_gate.sv'
    script='create_project {%s} -project_type rtl -force -syn_tool ads -in_process\n'%(folder/'gate.pds').as_posix()
    script+='set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676\n'
    script+='add_design {%s} -library work\n'%source.as_posix()
    script+='set_option -options {top_module gmii_fcs_pair_gate top_library work verilog_standard SystemVerilog} [get_filesets design_1]\n'
    script+='launch_tasks [get_tasks syn_1] -to_action synthesize\nwait_on_tasks [get_tasks syn_1] -to_action synthesize -timeout 3\nsave_project\nexit\n'
    path=folder/'synth.tcl'
    path.write_text(script,'utf-8')
    c.step(folder,'pds',[c.PDS,'-file',path],240)

def board_prepare(attempt,package_attempt=None):
    package=c.OUT/('board_package_r%d'%(package_attempt or attempt))
    digest=c.sha(package/'PACKAGE.json')
    folder=c.OUT/('board_acceptance_r%d'%attempt)
    folder.mkdir(exist_ok=False)
    old='C:/Users/xj_desktop/c10_async_video_20261103_r1'
    new='C:/Users/xj_desktop/c10_async_video_fcs_20261103_r%d'%attempt
    old_sha='f28e3793432e228adc6060fbac6294eb4e95d261a5f130eb7ffb09764e405962'
    for name in ['remote_stage.py','field_service.py','remote_launch.py','remote_status.py','remote_terminal.py']:
        text=(PARENT/'board_acceptance_r1'/name).read_text('utf-8')
        text=text.replace(old,new).replace(old_sha,digest)
        (folder/name).write_text(text,'utf-8')
    if c.OUT!=REPAIR_ROOT:
        new='C:/Users/xj_desktop/c10_async_demo_continuous_20261103_r%d'%attempt
        for name in ['remote_stage.py','remote_launch.py','remote_status.py','remote_terminal.py']:
            path=folder/name
            path.write_text(path.read_text('utf-8').replace('C:/Users/xj_desktop/c10_async_video_fcs_20261103_r%d'%attempt,new),'utf-8')
        shutil.copy2(c.REPO/'experiments/vision_video/npu_camera_field_service.py',folder/'field_service.py')
        path=folder/'remote_launch.py'
        text=path.read_text('utf-8')
        text=c.replace(text,"str(root/'field_service.py')+'\"'", "str(root/'field_service.py')+'\" --manifest-sha "+digest+" --until-stop --video-fps 20'")
        text=text.replace('Approved30second async acceptance','Approved until-stop continuous demo')
        path.write_text(text,'utf-8')
    c.save(folder/'ENTRY.json',dict(package=str(package),manifest_sha256=digest,remote_root=new,
        duration_seconds=None if c.OUT!=REPAIR_ROOT else 30,video_fps=20 if c.OUT!=REPAIR_ROOT else 10,automatic_retry=False,
        evidence='Own unique result directory;original first async FAIL preserved',board_access=False))
    print(json.dumps(dict(folder=str(folder),remote_root=new,manifest_sha256=digest)),flush=True)

if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('action',choices=['prepare','demo-prepare','mdio-test','mdio-synth','gate-test','diag-test','gate-synth','health-test','firmware','host','host-test','soc-synth','physical','implement','package','board-prepare'])
    p.add_argument('--demo',action='store_true',help='Isolated continuous-demo candidate;preserve original repair')
    p.add_argument('--engine',default='modelsim',choices=['modelsim','verilator'])
    p.add_argument('--stage')
    p.add_argument('--attempt',type=int,default=1)
    p.add_argument('--package-attempt',type=int)
    p.add_argument('--entry',type=int,default=1,help='Tool-entry repair only;preserve first logs and reuse database')
    args=p.parse_args()
    if args.demo:c.OUT=REPAIR_ROOT/'demo_continuous_r1'
    if args.action=='demo-prepare':demo_prepare()
    elif args.action=='mdio-test':mdio_test(args.attempt)
    elif args.action=='mdio-synth':mdio_synth()
    elif args.action=='prepare':prepare()
    elif args.action=='gate-test':gate_test(args.engine,args.attempt)
    elif args.action=='diag-test':diag_test(args.attempt)
    elif args.action=='health-test':health_test(args.attempt)
    elif args.action=='gate-synth':gate_synth()
    elif args.action=='board-prepare':board_prepare(args.attempt,args.package_attempt)
    elif args.action=='firmware':
        shutil.copytree(c.OUT/'firmware',c.OUT/('firmware_before_rebuild_r%d'%args.attempt))
        shutil.copy2(c.HERE/'async_health.h',c.OUT/'firmware')
        c.firmware()
    elif args.action=='host-test':c.host_test(args.attempt)
    elif args.action=='host':c.host()
    elif args.action=='soc-synth':c.synthesize('soc',args.attempt)
    elif args.action=='implement':
        physical=importlib.import_module('physical')
        folder=c.OUT/('soc_synth_r%d'%args.attempt)
        result=json.loads((folder/'RESULT.json').read_text('utf-8'))
        assert result['status']=='PASS_SYNTHESIS_ONLY'
        physical.constraints(folder)
        for stage in ['dev_map','place','route','route_optimize']:
            physical.physical(folder,stage)
        physical.sta(folder)
        physical.bitstream(folder)
        importlib.import_module('package').build(args.attempt)
    elif args.action=='physical':
        physical=importlib.import_module('physical')
        folder=c.OUT/('soc_synth_r%d'%args.attempt)
        if args.stage=='constraints':physical.constraints(folder)
        elif args.stage=='sta':physical.sta(folder,args.entry)
        elif args.stage=='bitstream':physical.bitstream(folder)
        else:physical.physical(folder,args.stage,args.entry)
    elif args.action=='package':importlib.import_module('package').build(args.attempt)
