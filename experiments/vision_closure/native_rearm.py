"""Isolated native rearm integration; never modify the routed IRQ snapshot."""
import argparse
import difflib
import os
from pathlib import Path
import shutil
import subprocess
import run as c
import cpu
from implementation import no_other_heavy

OUT=c.OUT/'native_rearm_r1'
OBJ='/tmp/c10-closure-native-rearm-r1-obj'
HERE=Path(__file__).resolve().parent


def prepare():
    no_other_heavy();c.verify()
    baseline=c.read(cpu.OUT/'PREPARED.json')
    for path,digest in baseline['source_sha256'].items():
        if c.sha(path)!=digest:raise RuntimeError('CPU-qualified input changed')
    OUT.mkdir(exist_ok=False)
    source=OUT/'source';source.mkdir()
    replacements={}
    patches=[]
    def snapshot(name,original,text):
        path=source/name;path.write_text(text)
        replacements[name]=path
        patches.extend(difflib.unified_diff(original.splitlines(True),text.splitlines(True),fromfile='qualified/'+name,tofile='rearm/'+name))
    endpoint=(cpu.OUT/'source/vision_soc_endpoint.sv').read_text()
    original=endpoint
    endpoint=cpu.replace(endpoint,'wire run_n=npu_rst_n&&started,run_ui=rst_n&&ui_go[1];',
        'wire run_n=npu_rst_n&&started&&lifecycle_n,run_ui=rst_n&&ui_go[1]&&lifecycle_ui;')
    block=''' wire lifecycle_n,lifecycle_ui,rearm_busy,rearm_done,rearm_rejected,rearm_fault;
 wire[31:0]frame_generation;
 wire read_idle_n,read_idle_ui,writer_idle_n,writer_idle_ui;
 wire retired=started&&finish_seen&&gop==73&&!active&&!launch&&!post_busy;
 wire result_acked=!post_done&&!gvisible&&!op0_visible&&!irq_pending;
 wire local_idle=read_idle_n&&writer_idle_n&&kw_cmd_ready&&!kr_cmd&&!kw_cmd&&!kw_valid&&
                 !post_rcmd&&!sp_valid&&!active&&!launch&&!post_busy&&k_ready&&!ack_valid&&!(|tr_valid);
 wire native_idle=read_idle_ui&&writer_idle_ui&&!nw_pending_b_i&&!nw_req_o&&!nr_req_o;
 vision_frame_rearm lifecycle(.nclk(npu_clk),.nrst_n(npu_rst_n),.uclk(clk),.urst_n(rst_n),
  .request(n_wr_en&&n_wr_addr==12'h048&&n_wr_data==1),.frame_done(retired),
  .results_acked(result_acked),.irq_pending(irq_pending),.error_i(protocol_error),
  .idle_n(local_idle),.idle_ui(native_idle),.quiesce(rearm_busy),
  .data_nrst_n(lifecycle_n),.data_urst_n(lifecycle_ui),.complete(rearm_done),
  .rejected(rearm_rejected),.fault(rearm_fault),.generation(frame_generation));
'''
    split=block.index(' wire retired=')
    endpoint=cpu.replace(endpoint,' reg started,control_error,',block[:split]+' reg started,control_error,')
    endpoint=cpu.replace(endpoint,'endmodule',block[split:]+'endmodule')
    endpoint=cpu.replace(endpoint,"12'h000:n_rd_data=32'h50313702;","12'h000:n_rd_data=32'h50313703;\n   12'h048:n_rd_data={28'd0,rearm_fault,rearm_rejected,rearm_done,rearm_busy};\n   12'h04c:n_rd_data=frame_generation;")
    endpoint=cpu.replace(endpoint,'assign protocol_error=control_error||','assign protocol_error=rearm_fault||control_error||')
    endpoint=cpu.replace(endpoint,'if(!npu_rst_n)begin\n   started<=0;','if(!npu_rst_n||!lifecycle_n)begin\n   started<=0;')
    endpoint=cpu.replace(endpoint,'1:if(started)control_error<=1;','1:if(started||rearm_busy)control_error<=1;')
    endpoint=cpu.replace(endpoint,"12'h044:begin end","12'h044,12'h048:begin end")
    endpoint=cpu.replace(endpoint,'irq_events(.clock(npu_clk),.reset_n(npu_rst_n),','irq_events(.clock(npu_clk),.reset_n(npu_rst_n&&lifecycle_n),')
    endpoint=cpu.replace(endpoint,'.source_clk(npu_clk),.source_rst_n(npu_rst_n),','.source_clk(npu_clk),.source_rst_n(npu_rst_n&&lifecycle_n),')
    endpoint=cpu.replace(endpoint,'shared_reads(.clk(npu_clk),.rst_n(run_n),.ui_clk(clk),.ui_rst_n(run_ui),',
        'shared_reads(.clk(npu_clk),.rst_n(run_n),.ui_clk(clk),.ui_rst_n(run_ui),\n  .idle_n_o(read_idle_n),.idle_ui_o(read_idle_ui),')
    endpoint=cpu.replace(endpoint,'writer(.clk(npu_clk),.rst_n(run_n),.ui_clk(clk),.ui_rst_n(run_ui),',
        'writer(.clk(npu_clk),.rst_n(run_n),.ui_clk(clk),.ui_rst_n(run_ui),\n  .idle_n_o(writer_idle_n),.idle_ui_o(writer_idle_ui),')
    snapshot('vision_soc_endpoint.sv',original,endpoint)
    sources=[Path(p) for p in baseline['source_sha256'] if p.endswith(('.v','.sv'))]
    reader=next(p for p in sources if p.name=='p125_unified_tagged_read_engine.sv')
    original=reader.read_text();text=original
    text=cpu.replace(text,' input logic nr_valid,nr_done,nr_error\n);',' input logic nr_valid,nr_done,nr_error,\n output wire idle_n_o,idle_ui_o\n);')
    text=cpu.replace(text,'wire cq_space,cq_valid,cq_take;','wire cq_space,cq_valid,cq_take,cq_empty;')
    text=cpu.replace(text,'.rd_payload_o(cq_payload),.rd_empty_o());','.rd_payload_o(cq_payload),.rd_empty_o(cq_empty));')
    text=cpu.replace(text,'wire[N-1:0]rx_space,rx_valid,rx_take;','wire[N-1:0]rx_space,rx_valid,rx_take,rx_empty;')
    text=cpu.replace(text,'.rd_payload_o(rx_payload),.rd_empty_o());','.rd_payload_o(rx_payload),.rd_empty_o(rx_empty[i]));')
    declaration='logic[31:0]execute_addr,execute_base,prepared_addr;'
    text=cpu.replace(text,declaration,'')
    text=cpu.replace(text,' assign nr_req=',declaration+'\n assign nr_req=')
    text=text.replace('endmodule','''// Observability only: no state or data-path scheduling is changed.
 assign idle_n_o=rst_n&&!(|client_active)&&!(|cmd_pending)&&(&rx_empty);
 assign idle_ui_o=ui_control_n&&cq_empty&&!native_pending&&!native_active&&
                    !(|context_active)&&!(|available)&&!(|used);
endmodule''',1)
    snapshot(reader.name,original,text)
    writer=next(p for p in sources if p.name=='p125_mirror_writeback.sv')
    original=writer.read_text();text=original
    text=cpu.replace(text,'output logic[31:0]ui_fill_drain_overlap,ui_credit_wait\n);',
        'output logic[31:0]ui_fill_drain_overlap,ui_credit_wait,\n output wire idle_n_o,idle_ui_o\n);')
    text=cpu.replace(text,'wire qv,qr;','wire qv,qr,packet_empty,ack_empty;')
    text=cpu.replace(text,'.rd_payload_o(qp),.rd_empty_o());','.rd_payload_o(qp),.rd_empty_o(packet_empty));')
    text=cpu.replace(text,'.rd_payload_o(ack),.rd_empty_o());','.rd_payload_o(ack),.rd_empty_o(ack_empty));')
    text=text.replace('endmodule','''assign idle_n_o=rst_n&&!s_valid&&!m_valid&&ack_empty;
 assign idle_ui_o=ui_rst_n&&empty&&packet_empty&&!ack_put&&!nw_req;
endmodule''',1)
    snapshot(writer.name,original,text)
    (source/'rtl.patch').write_text(''.join(patches))
    compatible=c.read(c.REPO/'evidence/C10_VISION_NATIVE_20261030/CONTROL_MODELSIM_r3.json')['sources']
    post=next(Path(p) for p in compatible if Path(p).name=='bbl_npu_yolo_post_candidate.sv')
    if c.sha(post)!=compatible[str(post)]:raise RuntimeError('normalized post changed')
    replacements[post.name]=post
    sources=[replacements.get(p.name,p) for p in sources]+[HERE/'vision_frame_rearm.sv']
    firmware=OUT/'firmware';firmware.mkdir()
    service=(c.OUT/'firmware_r1/npu_service.c').read_text()
    service=cpu.replace(service,'0x50313702','0x50313703')
    task=service.index('void soc_npu_task(void *argument)')
    service=service[:task]+'''static int native_rearm(void)
{
    const uint32_t expected=npu_read(0x04c)+1u;
    /* The CPU has copied every detection before releasing post output. */
    npu_write(0x600,2u);
    npu_write(0x044,1u);
    (void)npu_read(0x044);
    __asm__ volatile("fence iorw,iorw" ::: "memory");
    for(unsigned i=0;i<10000u;++i) {
        if (!(npu_read(0x044)&1u)) break;
        if (i==9999u) return -1;
    }
    npu_write(0x048,1u);
    for(unsigned i=0;i<10000u;++i) {
        uint32_t status=npu_read(0x048);
        if(status&8u) return -2;
        if(!(status&1u)&&npu_read(0x04c)==expected) {
            if(npu_read(0x004)!=0u || npu_read(0x044)!=0u) return -3;
            execution_started=0u;
            npu_write(0x0f0,UINT32_C(0x92000000)|expected);
            return 0;
        }
    }
    return -4;
}

void soc_npu_task(void *argument)
{
    (void)argument;
    while (!soc_npu_fault && soc_npu_payload_state == PAYLOAD_PENDING)
        vTaskDelay(pdMS_TO_TICKS(10u));
    for(unsigned frame=0;frame<2u;++frame) {
        if(soc_npu_execute(C10_RUN_MODE,&soc_npu_result)!=0) break;
        if(frame==0u && native_rearm()!=0) {
            soc_npu_fault=UINT32_C(0x8001);
            npu_write(0x0f0,UINT32_C(0xbad08001));
            break;
        }
    }
    vTaskDelete(NULL);
}
'''
    (firmware/'npu_service.c').write_text(service)
    build=(c.OUT/'firmware_r1/build.sh').read_text()
    build=cpu.replace(build,cpu.wsl(c.OUT/'firmware_r1/npu_service.c'),cpu.wsl(firmware/'npu_service.c'))
    (firmware/'build.sh').write_bytes(build.replace('\r\n','\n').encode())
    host=(cpu.OUT/'source/cpu_compare.cpp').read_text()
    host=cpu.replace(host,'unsigned submits=0,cpu_reports=0;','unsigned submits=0,cpu_reports=0,frames=0,rearm_markers=0;uint32_t weights_crc=0,camera_crc=0;')
    host=cpu.replace(host,'check(d.kernel_op==completed,"kernel launch order");','check(d.kernel_op==completed%74,"kernel launch order");')
    a=host.index('    if(v==0x600dcafe){')
    b=host.index('\n   }\n  }\n  if(d.rd_valid_i',a)
    host=host[:a]+'''    if(v==0x600dcafe){
     check(!fault&&completed==(frames+1)*74&&cpu_reports==74&&submits==72&&observed==(frames+1)*943600,"CPU frame coverage");
     check(aw==br&&!bpending&&!wactive&&!ractive&&!rvalid,"CPU frame DMA drain");
     check(products==(frames+1)*4371456000ull&&d.useful_products==4371456000ull,"CPU frame MAC count");
     check(crc(mem.data()+0x4000000,0x4000000)==weights_crc&&crc(mem.data()+0x2800000,2764800)==camera_crc,"static DDR changed across frame");
     ++frames;cpu_reports=0;submits=0;
     std::cout<<"CLOSURE_CPU_REARM_FRAME_PASS frame="<<frames<<" ops="<<completed<<" CPU_cycles="<<ui<<" NPU_cycles="<<npu<<" RAW_words="<<observed<<" MAC="<<products<<" AR="<<ar<<" AW="<<aw<<" B="<<br<<std::endl;
     if(frames==2){
      check(rearm_markers==1&&irq_acks>=148&&ticks>0,"CPU rearm IRQ/timer coverage");
      std::cout<<"CLOSURE_CPU_TWO_FRAME_PASS frames=2 ops=148 conv=126 detections=8 static_reload=0 rearm=1 CPU_cycles="<<ui<<" NPU_cycles="<<npu<<" AR="<<ar<<" AW="<<aw<<" B="<<br<<" IRQ_EOI="<<irq_acks<<std::endl;done=true;
     }
    }
    if((v&0xff000000)==0x92000000){
     check(frames==1&&rearm_markers==0&&(v&255)==1,"CPU rearm generation");
     check(aw==br&&!bpending&&!wactive&&!(ractive&&!rcpu),"rearm marker before native DMA drain");
     ++rearm_markers;
     // Poison all produced tensors again. No reload/reset of static DDR,
     // CPU/cache/FreeRTOS/timer/MMIO or the shared physical DMA is permitted.
     std::memset(mem.data(),0xa5,0x2800000);std::memset(valid.data(),0,0x2800000/16);
     prechecked=false;preseen.assign(preseen.size(),0);
    }''' + host[b:]
    host=cpu.replace(host,'check(ui<150000000,','check(ui<280000000,')
    host=cpu.replace(host,' void run(const std::string&root){\n  while(!done)',
        ' void run(const std::string&root){\n  weights_crc=crc(mem.data()+0x4000000,0x4000000);camera_crc=crc(mem.data()+0x2800000,2764800);\n  while(!done)')
    (source/'cpu_compare.cpp').write_text(host)
    files=sources+[source/'cpu_compare.cpp',firmware/'npu_service.c',firmware/'build.sh']
    c.write(OUT/'PREPARED.json',{'status':'PREPARED_NOT_PASS','source_sha256':{str(p):c.sha(p) for p in files},
        'firmware':str(firmware/'image/freertos_demo.app.bin'),
        'scope':'ISOLATED_NEW_REARM_RTL_REAL_CPU_FREERTOS_TWO_IDENTICAL_RAW_CAMERA_FULL74_GOLDEN_STATIC_MODEL_SIM_ONLY_SHARED_DMA_DDR_MODEL; not routed RTL, SD same-run, dynamic-camera or BOARD',
        'contract':'Only after op73 + post completion + CPU copied results + post ACK + IRQ W1C + actual per-domain FIFO/engine/bridge/B idle; four-phase reset handshake; CPU/DDR/shared DMA never reset; static DDR never reloaded',
        'rtl_diff':str(source/'rtl.patch')})
    print('NATIVE_REARM_PREPARED_NOT_PASS')


def repair_declarations():
    no_other_heavy()
    manifest=c.read(OUT/'PREPARED.json')
    archive=OUT/'declaration_binding_failure';archive.mkdir(exist_ok=False)
    shutil.copy2(OUT/'PREPARED.json',archive/'PREPARED.json')
    for name in ['vision_soc_endpoint.sv','p125_unified_tagged_read_engine.sv']:
        path=OUT/'source'/name
        if c.sha(path)!=manifest['source_sha256'][str(path)]:raise RuntimeError('failed source changed')
        shutil.copy2(path,archive/name)
        text=path.read_text()
        if name=='vision_soc_endpoint.sv':
            a=text.index(' wire retired=');b=text.index(' reg started,control_error,',a)
            block=text[a:b];text=text[:a]+text[b:]
            text=cpu.replace(text,'endmodule',block+'endmodule')
        else:
            decl='logic[31:0]execute_addr,execute_base,prepared_addr;'
            text=cpu.replace(text,decl,'');text=cpu.replace(text,' assign nr_req=',decl+'\n assign nr_req=')
        path.write_text(text);manifest['source_sha256'][str(path)]=c.sha(path)
    compatible=c.read(c.REPO/'evidence/C10_VISION_NATIVE_20261030/CONTROL_MODELSIM_r3.json')['sources']
    old=next(p for p in manifest['source_sha256'] if Path(p).name=='bbl_npu_yolo_post_candidate.sv')
    post=next(p for p in compatible if Path(p).name=='bbl_npu_yolo_post_candidate.sv')
    if c.sha(post)!=compatible[post]:raise RuntimeError('compatible post changed')
    del manifest['source_sha256'][old];manifest['source_sha256'][post]=c.sha(post)
    manifest['declaration_binding_recovery']={'archive':str(archive),'first_failure_log':str(OUT/'control/compile.log'),
        'first_failure_sha256':c.sha(OUT/'control/compile.log'),'change':'Only move endpoint lifecycle equations/instance after declarations; hoist execute_addr declaration; use already verified declaration-only post normalization in both tools. No arithmetic/control expression or firmware changed.'}
    c.write(OUT/'PREPARED.json',manifest)
    print('NATIVE_REARM_DECLARATIONS_REPAIRED_NOT_FUNCTIONAL_PASS')


def run(stage):
    no_other_heavy()
    prepared=c.read(OUT/'PREPARED.json')
    for p,digest in prepared['source_sha256'].items():
        if c.sha(p)!=digest:raise RuntimeError('prepared rearm source changed')
    if (OUT/(stage+'.json')).exists():raise RuntimeError('preserve first stage result; no automatic retry')
    if stage=='firmware':
        result=c.step(OUT,stage,['wsl','-d','Ubuntu-A','--','env','C10_FIRMWARE_OUT='+cpu.wsl(OUT/'firmware/image'),
            'C10_RUN_MODE=GOLDEN_TEST','C10_SIM_ONLY_PRELOADED=1','bash',cpu.wsl(OUT/'firmware/build.sh')],120)
    elif stage=='build':
        command=c.read(cpu.OUT/'build.json')['command']
        includes=[v for v in command if v.startswith('+incdir+')]
        sources=[Path(p) for p in prepared['source_sha256'] if p.endswith(('.v','.sv'))]
        result=c.step(OUT,stage,['wsl','-d','Ubuntu-A','--cd',cpu.wsl(OUT),'--','verilator','--cc','--exe','--build','--assert',
            '-DPRINTF_COND=0','-Wno-fatal','--unroll-count','1024','--unroll-stmts','100000','-j','2',
            '--top-module','vision_native_sim','--Mdir',OBJ,'-o','sim','-CFLAGS','-std=c++17 -O2',*includes,
            *[cpu.wsl(p) for p in sources],cpu.wsl(OUT/'source/cpu_compare.cpp')],420)
    elif stage in ['control','control2']:
        old=c.read(c.REPO/'evidence/C10_VISION_NATIVE_20261030/CONTROL_MODELSIM_r3.json')
        by_name={Path(p).name:Path(p) for p in prepared['source_sha256'] if Path(p).parent==OUT/'source'}
        sources=[]
        for path,digest in old['sources'].items():
            if c.sha(path)!=digest:raise RuntimeError('control reference changed')
            if Path(path).name!='tb_control.sv':sources.append(by_name.get(Path(path).name,Path(path)))
        sources += [HERE/name for name in ['vision_frame_rearm.sv','vision_irq_events.sv','vision_irq_cdc.sv']]
        folder=OUT/stage;folder.mkdir(exist_ok=False)
        bench=(c.REPO/'experiments/vision_native/tb_control.sv').read_text().replace('50313701','50313703')
        bench=cpu.replace(bench,"write_reg(8,4);rejected();", "write_reg('h048,1);repeat(20)@(negedge clk);read_check('h04c,0);read_check(4,0);\n  write_reg(8,4);rejected();")
        (folder/'tb_control.sv').write_text(bench);sources.append(folder/'tb_control.sv')
        for p in (c.BASE/'native_r3').rglob('*.mem'):
            q=folder/p.relative_to(c.BASE/'native_r3');q.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(p,q)
        script=folder/'run.do';script.write_text('onerror {quit -force -code 1}\nonbreak {quit -force -code 1}\nrun -all\nif {![file exists qualification.done]} {quit -force -code 2}\nquit -force -code 0\n')
        temp=folder/'temp';temp.mkdir();env=dict(os.environ,TEMP=str(temp),TMP=str(temp))
        tool=Path('A:/modletech64_2020.4/win64')
        steps=[]
        for name,cmd,budget in [('library',[tool/'vlib.exe','work'],30),('compile',[tool/'vlog.exe','-sv',*sources],90),
                                 ('execute',[tool/'vsim.exe','-c','-t','1ps','work.tb_control','-do',script],90)]:
            item=c.step(folder,name,cmd,budget,env=env);steps.append(item)
            if item['exit_code']:break
        log=(folder/'execute.log').read_text(errors='replace') if (folder/'execute.log').exists() else ''
        result={'status':'PASS_MODELSIM_REAL_ENDPOINT_CONTROL' if len(steps)==3 and not any(v['exit_code'] for v in steps) and 'NATIVE_CONTROL_PASS cases=4' in log else 'FAIL_ENDPOINT_CONTROL',
                'exit_code':next((v['exit_code'] for v in steps if v['exit_code']),0),'steps':steps,
                'source_sha256':{str(p):c.sha(p) for p in sources}}
        c.write(OUT/(stage+'.json'),result);c.write(c.EVIDENCE/('NATIVE_REARM_'+stage.upper()+'.json'),result)
    elif stage=='execute':
        if any(c.read(OUT/(name+'.json'))['exit_code'] for name in ['firmware','build','control2']):raise RuntimeError('build prerequisite')
        folder=OUT/'normal';folder.mkdir(exist_ok=False)
        for p in (c.BASE/'native_r3').rglob('*.mem'):
            q=folder/p.relative_to(c.BASE/'native_r3');q.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(p,q)
        result=c.step(folder,stage,['wsl','-d','Ubuntu-A','--cd',cpu.wsl(folder),'--','timeout','--signal=TERM','--kill-after=5s',
            '1350s',OBJ+'/sim',cpu.wsl(c.BASE.parent/'vision_graph_r1/graph_fixtures_v2'),
            '/mnt/a/PDS-D750-c10-golden-inputs-20261028/sim/deps/workload','0',cpu.wsl(Path(prepared['firmware']))],1370)
        log=(folder/'execute.log').read_text(errors='replace')
        result['status']='PASS_REAL_CPU_TWO_FRAME_SIM_ONLY' if result['exit_code']==0 and 'CLOSURE_CPU_TWO_FRAME_PASS' in log else 'FAIL_TWO_FRAME_SEE_FIRST_ROOT_CAUSE'
        result['scope']=prepared['scope']
        result['markers']=[line for line in log.splitlines() if line.startswith(('CLOSURE_CPU_REARM_FRAME_PASS','CLOSURE_CPU_TWO_FRAME_PASS'))]
        result['prepared_sha256']=c.sha(OUT/'PREPARED.json')
        result['firmware_sha256']=c.sha(prepared['firmware'])
        result['binary_sha256']=subprocess.check_output(['wsl','-d','Ubuntu-A','--','sha256sum',OBJ+'/sim']).decode().split()[0]
        c.write(c.EVIDENCE/'NATIVE_REARM_CPU.json',result)
    else:raise RuntimeError('unknown stage')
    print(result['status'],result.get('seconds'),flush=True)
    if result['exit_code'] or result['status'].startswith('FAIL'):raise RuntimeError('preserve first rearm failure')


def collect():
    prepared=c.read(OUT/'PREPARED.json')
    result=c.read(c.EVIDENCE/'NATIVE_REARM_CPU.json')
    if result['status']!='PASS_REAL_CPU_TWO_FRAME_SIM_ONLY':raise RuntimeError('two-frame result not qualified')
    log=OUT/'normal/execute.log'
    if c.sha(log)!=result['log_sha256'] or c.sha(OUT/'PREPARED.json')!=result['prepared_sha256']:
        raise RuntimeError('two-frame evidence changed')
    for path,digest in prepared['source_sha256'].items():
        if c.sha(path)!=digest:raise RuntimeError('two-frame source changed')
    result['log']=str(log)
    result['prepared_manifest']={'path':str(OUT/'PREPARED.json'),'sha256':result['prepared_sha256']}
    result['source_sha256']=prepared['source_sha256']
    reference=c.read(c.EVIDENCE/'CPU_QUALIFICATION.json')
    for path,item in reference['workload_firmware_sha256'].items():
        if 'firmware' not in path and c.sha(path)!=item['sha256']:
            raise RuntimeError('frozen workload changed')
    result['reference_workload_and_tools']={'path':str(c.EVIDENCE/'CPU_QUALIFICATION.json'),
                                         'sha256':c.sha(c.EVIDENCE/'CPU_QUALIFICATION.json')}
    result['tools']=reference['tools']
    result['tools'].pop('binary_sha256',None)
    c.write(c.EVIDENCE/'NATIVE_REARM_CPU.json',result)
    print('NATIVE_REARM_EVIDENCE_REHASHED_NO_SIMULATION')


if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('stage',choices=['prepare','firmware','repair-declarations','control','control2','build','execute','collect'])
    args=p.parse_args()
    if args.stage=='prepare':prepare()
    elif args.stage=='repair-declarations':repair_declarations()
    elif args.stage=='collect':collect()
    else:run(args.stage)
