"""Isolated S41 programmable NPU. Never edits the selected S28 snapshot."""
import argparse,json,re,shutil,subprocess,sys,traceback
from pathlib import Path
import npu_cpu_plan_stage1 as p
from npu_post_math_screen import execute

OUT=p.ROUND/'S41_NPU_MICROPROGRAM_R1'
BASE=p.P125/'analysis/RESOURCE_S28_CPU125_FULL74_R1'
SIM=p.P125/'analysis/RESOURCE_S41_CPU125_FULL74_R1'
MOD='p125_graph74_microprogram'


def parent_evidence():
    if BASE.name=='RESOURCE_S34_CPU125_FULL74_R1':return p.ROUND/'S34_NPU_FINAL_RESOURCE_R1'
    assert BASE.name=='RESOURCE_S28_CPU125_FULL74_R1'
    return p.ROUND/'S28_NPU_RESOURCE_FOLLOWUP_R1'


def one(text,before,after):
    assert text.count(before)==1,(before,text.count(before))
    return text.replace(before,after,1)


def program():
    header=p.ROUND/'S04_CPU_PLAN_DELTA_R1/firmware/cpu_layer_plans.h'
    text=header.read_text()
    offsets=list(map(int,re.search(r'cpu_plan_offsets\[75\]\s*=\s*\{([^}]+)',text).group(1).split(',')))
    deltas=[(int(v,16),int(a,16)) for v,a in re.findall(r'\{(0x[0-9a-fA-F]+)u?,\s*(0x[0-9a-fA-F]+)u?\}',text)]
    assert len(deltas)==632 and len(offsets)==75
    words=[];trace=[];listing=[]
    def add(op,data,label):
        listing.append(dict(pc=len(words),opcode=op,data=data,label=label));words.append((op<<32)|data)
    def ctl(c,operand=0):
        add(12,c|(operand<<8),'CONTROL '+str(c)+' '+str(operand))
        if c!=7:
            a,d={0:(8,1),1:(8,2),2:(0x2c,operand),3:(8,4),4:(8,8),5:(0x600,1),6:(8,16)}[c]
            trace.append((a,d))
    def plan(op):
        for v,a in deltas[offsets[op]:offsets[op+1]]:
            assert 0x100<=a<0x130 and a%4==0
            add((a-0x100)//4,v,'PLAN '+str(op));trace.append((a,v))
    def bus(a,d):
        add(15,a,'BUS ADDRESS');add(0,d,'BUS PAYLOAD');trace.append((a,d))
    ctl(6);add(13,0,'WAIT RESET READY');ctl(0);plan(2);ctl(1);add(13,3,'WAIT OP1')
    cfg=[0x01f53b00,0x020b1e00,0x00500050,8,0x02161100,0x021b8c00,0x00280028,16,0x021e4b00,0x021fac00,0x00140014,32,26214]
    for i,v in enumerate(cfg):bus(0x610+4*i,v)
    for op in range(2,74):
        ctl(2,op);ctl(3)
        if op<73:plan(op+1)
        ctl(4)
        if op==61:ctl(5)
    ctl(7);add(14,0,'JUMP FRAME BEGIN')
    assert len(words)<1024,(len(words),len(trace))
    return words,trace,listing,dict(source=str(header),sha256=p.sha(header),words=len(words),config_writes=632,
        bits=len(words)*36,capacity_words=1024,frame_sequential_ops=list(range(74)),
        jump_scope='Frame/program boundary only; submit_op still must equal Fabric next_op.')


def endpoint(text):
    text=one(text,' wire n_wr_en,n_rd_en;wire [11:0] n_wr_addr,n_rd_addr;',
        ' wire h_wr_en,n_rd_en;wire[11:0]h_wr_addr;wire[31:0]h_wr_data;\n wire n_wr_en;wire [11:0] n_wr_addr,n_rd_addr;')
    text=one(text,'.n_wr_en_o(n_wr_en),.n_wr_addr_o(n_wr_addr),.n_wr_data_o(n_wr_data),',
        '.n_wr_en_o(h_wr_en),.n_wr_addr_o(h_wr_addr),.n_wr_data_o(h_wr_data),')
    insertion='''
 // Program upload stays on the existing real MMIO CDC. During autonomous
 // execution the sequencer owns the configuration port; host reads continue.
 wire seq_wr,seq_busy,seq_error,seq_pending;
 wire[11:0]seq_addr;wire[31:0]seq_data,seq_rd_data,seq_frames;
 wire graph_idle_n,graph_idle_ui,reader_idle_n,reader_idle_ui;
 wire idle_ui=graph_idle_ui&&reader_idle_ui&&!nw_pending_b_i&&!nr_req_o&&!nw_req_o;
 reg idle_ui_q;
 (* PAP_ASYNC_REG=1,syn_preserve=1 *)reg[1:0]idle_sync,reset_sync;
 always@(posedge clk or negedge rst_n)begin
  if(!rst_n)idle_ui_q<=0;else idle_ui_q<=idle_ui;
 end
 always@(posedge npu_clk or negedge npu_rst_n)begin
  if(!npu_rst_n)begin idle_sync<=0;reset_sync<=0;end
  else begin idle_sync<={idle_sync[0],idle_ui_q};reset_sync<={reset_sync[0],!run_ui};end
 end
 // Post busy deliberately remains asserted while done/results are held.
 // done is its completion contract; reader/writer idle closes DMA separately.
 wire frame_safe=started&&finish_seen&&post_done&&graph_idle_n&&reader_idle_n&&idle_sync[1];
 wire reset_ready=!run_n&&reset_sync[1];
 wire safe_load=(!started&&reset_ready)||frame_safe;
 wire host_seq_reg=h_wr_addr[11:5]==7'h04;
 assign n_wr_en=seq_wr||(h_wr_en&&!host_seq_reg&&!seq_busy);
 assign n_wr_addr=seq_busy?seq_addr:h_wr_addr;
 assign n_wr_data=seq_busy?seq_data:h_wr_data;
 p125_graph74_microprogram sequencer(.clk(npu_clk),.rst_n(npu_rst_n),
  .host_wr(h_wr_en),.host_addr(h_wr_addr),.host_data(h_wr_data),
  .rd_addr(n_rd_addr),.rd_data(seq_rd_data),.safe_load_i(safe_load),
  .engine_error_i(control_error||cpu_plan_error||engine_error||post_dma_error),
  .events_i({frame_safe,post_cmd_ready, gvisible,submit_ready,op1_visible,
   (op0_visible&&!op1_visible),!started,reset_ready}),
  .plan_locked_i(cpu_plan_locked),.plan_complete_i(cpu_plan_complete),
  .cmd_wr(seq_wr),.cmd_addr(seq_addr),.cmd_data(seq_data),
  .busy_o(seq_busy),.error_o(seq_error),.frame_pending_o(seq_pending),.frames_o(seq_frames));
'''
    text=one(text,' wire[371:0]cpu_plan;',insertion+' wire[371:0]cpu_plan;')
    text=one(text,'gvisible,op1_visible,op0_visible};','(seq_busy?seq_pending:gvisible),(seq_busy?1\'b0:op1_visible),(seq_busy?1\'b0:op0_visible)};')
    text=one(text,'(control_error||cpu_plan_error),','(control_error||cpu_plan_error||seq_error),')
    text=one(text,'assign protocol_error=control_error||engine_error||post_dma_error||cpu_plan_error;',
        'assign protocol_error=control_error||engine_error||post_dma_error||cpu_plan_error||seq_error;')
    text=one(text,"default:n_rd_data=n_rd_addr[11:8]==4'h6 ? post_cfg_data:32'd0;",
        "default:n_rd_data=n_rd_addr[11:5]==7'h04 ? seq_rd_data:(n_rd_addr[11:8]==4'h6 ? post_cfg_data:32'd0);")
    text=one(text,"     else control_error<=1;\n    end\n    12'h02c:",
        "     else if(n_wr_data==16)begin\n      if(!safe_load)control_error<=1;else begin started<=0;finish_seen<=0;peak<=0;finish_cycle<=0;end\n     end\n     else control_error<=1;\n    end\n    12'h02c:")
    # A host control write during autonomous execution is rejected, not silently
    # applied halfway through a command or descriptor.
    text=one(text,'   if(n_wr_en)case(n_wr_addr)',
        '   if(h_wr_en&&seq_busy&&!host_seq_reg)control_error<=1;\n   if(n_wr_en)case(n_wr_addr)')
    text=one(text,'   if(post_done&&!finish_seen)begin finish_cycle<=cycles;finish_seen<=1;end',
        '   if(!started)finish_seen<=0;\n   else if(post_done&&!finish_seen)begin finish_cycle<=cycles;finish_seen<=1;end')
    text=one(text,'shared_reads(.clk(npu_clk)',
        'shared_reads(.idle_n_o(reader_idle_n),.idle_ui_o(reader_idle_ui),.clk(npu_clk)')
    text=one(text,'engine(.cpu_plan_i(cpu_plan)',
        'engine(.frame_idle_n_o(graph_idle_n),.frame_idle_ui_o(graph_idle_ui),.cpu_plan_i(cpu_plan)')
    return text


def observability(name,text):
    if name=='p125_unified_tagged_read_engine.sv':
        text=one(text,' input logic clk,rst_n,ui_clk,ui_rst_n,',
            ' output wire idle_n_o,idle_ui_o,\n input logic clk,rst_n,ui_clk,ui_rst_n,')
        text=one(text,' logic native_pending,native_active,native_error;',
            ' assign idle_n_o=!(|client_active)&&!(|cmd_pending)&&!(|rx_valid)&&!(|s_cmd);\n assign idle_ui_o=!(|context_active)&&!native_pending&&!native_active&&!cq_valid;\n logic native_pending,native_active,native_error;')
    elif name=='p125_native_write_mux.sv':
        text=one(text,'module p125_native_write_mux(',
            'module p125_native_write_mux(\n output wire idle_o,')
        text=one(text,' logic active,pending,waiting,owner,prefer;',
            ' logic active,pending,waiting,owner,prefer;\n assign idle_o=!active&&!pending&&!waiting&&!(|s_req)&&!nw_pending_b;')
    elif name=='p125_mirror_writeback.sv':
        text=one(text,')(\n input logic clk',')(\n output wire idle_ui_o,\n input logic clk')
        text=one(text,' assign ack_put=', ' assign idle_ui_o=empty&&!qv;\n assign ack_put=')
    elif name=='p125_graph74_fabric.sv':
        text=one(text,'module p125_graph74_fabric(',
            'module p125_graph74_fabric(\n output wire frame_idle_n_o,frame_idle_ui_o,')
        text=one(text,' localparam IDLE=0,SWITCH_GEN=1,RUN_GEN=2,SWITCH_CHAIN=3,RUN_CHAIN=4,WAIT_ACK=5;',
            ''' localparam IDLE=0,SWITCH_GEN=1,RUN_GEN=2,SWITCH_CHAIN=3,RUN_CHAIN=4,WAIT_ACK=5;
 wire mux_idle_ui,writer_idle_ui;
 assign frame_idle_ui_o=mux_idle_ui&&writer_idle_ui;
 assign frame_idle_n_o=next_op==74&&state==IDLE&&!general_visible&&!job_busy&&
  !pf_valid&&!pf_loading&&!sw_active&&!sw_output_valid&&!(|sw_valid)&&pool_empty;
''')
        text=one(text,'ui_writes(.clk(ui_clk)','ui_writes(.idle_o(mux_idle_ui),.clk(ui_clk)')
        text=one(text,'chain_writer(.clk,','chain_writer(.idle_ui_o(writer_idle_ui),.clk,')
    return text


def firmware(source):
    begin=source.index(' if(rd(0)!=0x50313700u)fail(1);')
    end=source.index(' unsigned t=rd(0xc),ps;',begin)
    source=source[:begin]+''' if(rd(0)!=0x50313700u)fail(1);
 wr(0x80,1);
 for(unsigned i=0;i<NPU_PROGRAM_WORDS;i++){
  wr(0x84,npu_program[i].opcode);wr(0x88,npu_program[i].data);
 }
 if(rd(0x90)!=NPU_PROGRAM_WORDS)fail(0x390);
 wr(0x8c,1);
 unsigned begin=rd(0xc);wr(0x80,2);
 while(rd(0x80)&1u){if((rd(0x80)&2u)||(rd(4)&8u))fail(0x380);}
 if(rd(0x94)!=1)fail(0x394);
''' + source[end:]
    source=source.replace('#include "cpu_layer_plans.h"','#include "npu_program.h"')
    a=source.index('static void prepare_plan(');b=source.index('int main(void)',a)
    return source[:a]+source[b:]


def bench(source):
    # Preserve every byte/guard/RAW/Quant/B/Fence/detection oracle. Change only
    # the completion observer: actual sequencer ACK, instead of CPU report writes.
    old='''   if(ep.report_o!=last_report)begin
    if(ep.report_o[31:20]==12'hbad)$fatal(1,"CPU74 firmware failure %h state=%0d job=%0d products=%0d visible=%b op=%0d",ep.report_o,ep.engine.state,ep.engine.job_op,useful_products,ep.gvisible,ep.gop);
    if(ep.report_o[31:24]==8'h91)begin
     if(ep.report_o[23:0]!=cpu_reports)$fatal(1,"CPU completion order expected%0d got%h",cpu_reports,ep.report_o);
'''
    new='''   if(ep.report_o[31:20]==12'hbad)$fatal(1,"MICROPROGRAM firmware failure %h",ep.report_o);
   begin
    if(ep.seq_wr&&((ep.seq_addr==8&&(ep.seq_data==2||ep.seq_data==8))||
      (ep.seq_addr==8&&ep.seq_data==4&&ep.submit_op==2)))begin
     if((cpu_reports==0&&!(ep.op0_visible&&!ep.op1_visible))||
       (cpu_reports==1&&!ep.op1_visible)||(cpu_reports>=2&&(!ep.gvisible||int'(ep.gop)!=cpu_reports)))
       $fatal(1,"MICROPROGRAM actual publication/ACK order op=%0d",cpu_reports);
'''
    source=one(source,old,new)
    return source


def prepare():
    p.deadline();assert not OUT.exists() and not SIM.exists()
    OUT.mkdir();(OUT/'rtl').mkdir();(OUT/'firmware').mkdir()
    words,trace,listing,meta=program()
    (OUT/'program.memh').write_text(''.join(f'{w:09x}\n' for w in words))
    (OUT/'trace.memh').write_text(''.join(f'{a:03x}{v:08x}\n' for a,v in trace))
    p.save(OUT/'PROGRAM.json',dict(metadata=meta,listing=listing,trace_writes=len(trace)))
    h='#include <stdint.h>\n#define NPU_PROGRAM_WORDS '+str(len(words))+'\nstatic const struct {uint32_t data;uint32_t opcode;} npu_program[]={\n'
    h+=''.join(f' {{0x{w&0xffffffff:08x}u,{w>>32}u}},\n' for w in words)+'};\n'
    (OUT/'firmware/npu_program.h').write_text(h)
    changed=['p125_graph74_cpu_endpoint.sv','p125_graph74_fabric.sv','p125_unified_tagged_read_engine.sv','p125_native_write_mux.sv','p125_mirror_writeback.sv']
    for name in changed:
        text=(BASE/'rtl'/name).read_text()
        (OUT/'rtl'/name).write_text(endpoint(text) if name==changed[0] else observability(name,text))
    shutil.copyfile(Path(__file__).with_suffix('.sv'),OUT/'rtl'/f'{MOD}.sv')
    src=BASE/'firmware/graph74_main.c';(OUT/'firmware/graph74_main.c').write_text(firmware(src.read_text()))
    (OUT/'tb_graph74.sv').write_text(bench((BASE/'rtl/tb_graph74.sv').read_text()))
    shutil.copyfile(__file__,OUT/'launcher.py')
    p.save(OUT/'SCOPE.json',dict(timestamp=p.now(),parent=str(BASE),NPU_MHz=100,CPU_UI_MHz=125,
        thread_max=4,serial=True,CPU_core_edits=False,datapath_edits=False,post_synth_only=True,
        net_LUT_target_delta=0,provisional_LUT_delta_review_ceiling=500,measured=False,
        program_RAM_proposal='1024x36 inferred synchronous block RAM, actual mapping pending',
        finite_and_infinite_loops=True,automatic_repeat_optional=True,
        results_ownership='Default host-release between frames; auto_repeat deliberately overwrites same output addresses. Read stable results after stop/finite completion.',
        source_changes=changed,new_module=MOD,
        full74_observer_change='CPU report timing replaced by actual sequencer completion ACK; all independent numeric/DDR/Fence checks retained.',
        workload_cycles='Fresh NPU active-window and host upload-inclusive CPU window reported separately; upload is amortized across frames.',
        deadline=p.read(p.ROUND/'POLICY.json')['deadline_utc'],promoted=False))
    p.save(OUT/'INPUT_MANIFEST.json',dict(timestamp=p.now(),parent=str(BASE),
        parent_manifest_sha256=p.sha(BASE/'INPUT_MANIFEST.json'),
        files={f.relative_to(OUT).as_posix():p.sha(f) for f in OUT.rglob('*') if f.is_file()},full74=False,promoted=False))
    print(dict(prepared=str(OUT),program=meta),flush=True)


def verify():
    m=p.read(OUT/'INPUT_MANIFEST.json')
    for n,h in m['files'].items():assert p.sha(OUT/n)==h,n
    return m


def local_prepare():
    verify();d=OUT/'local';d.mkdir(exist_ok=False)
    for name in ['program.memh','trace.memh']:shutil.copyfile(OUT/name,d/name)
    shutil.copyfile(OUT/'rtl'/f'{MOD}.sv',d/f'{MOD}.sv')
    shutil.copyfile(Path(__file__).with_name('npu_microprogram_tb.sv'),d/'tb.sv')
    p.save(d/'INPUT_MANIFEST.json',dict(files={f.name:p.sha(f) for f in d.iterdir() if f.is_file()},
        oracle='Every actual emitted write versus frozen full 74 configuration/control trace. Independent stalls, automatic/manual multi-frame, stop, bounds, malformed, host conflicts, engine fault, overflow and two negative controls. Datapath not included.'))


def compiler_oracle():
    verify();words=[int(x,16) for x in(OUT/'program.memh').read_text().splitlines()]
    rows,_,_=p.tables();sc,bits=p.schema(rows);assert bits==372
    state=(1<<372)-1;pc=0;op=0;next_op=2;frames=0;submits=0;steps=0;post_starts=0
    # Reference configurations are reconstructed from the original hardware
    # descriptor/prefetch/fusion tables, independently of the S04 delta header.
    while frames<3:
        steps+=1;assert steps<10000
        ins=words[pc];code=ins>>32;data=ins&0xffffffff
        if code<12:
            mask=((1<<32)-1)<<(32*code)
            state=(state&~mask)|(data<<(32*code));state&=(1<<bits)-1
        elif code==12:
            c=data&7
            if c==2:op=(data>>8)&127
            elif c==3:
                assert op==next_op and 2<=op<74,(op,next_op)
                assert state==p.pack(rows[op],sc),(frames,op,hex(state),hex(p.pack(rows[op],sc)))
                submits+=1
            elif c==4:next_op+=1
            elif c==5:assert next_op==62;post_starts+=1
            elif c==6:next_op=2
            elif c==7:assert next_op==74;frames+=1
        elif code==14:assert data==0;pc=0;continue
        elif code==15:
            assert 0x610<=data<=0x640 and data%4==0
            pc+=1
        pc+=1
    assert submits==216 and post_starts==3
    p.save(OUT/'COMPILER_ORACLE.json',dict(timestamp=p.now(),passed=True,frames=frames,operator_submits=submits,
        packed_bits=bits,independent_reference='Original A24 hardware descriptor, prefetch and fusion tables, not the delta header used by the program compiler.',
        arbitrary_initial_plan_bits=True,program_words=len(words),original_CPU_hash=p.sha(BASE/'rtl/VexiiRiscv.v'),
        frozen_selected_CPU_hash=p.sha(p.ROUND/'S19_SOC_COREMARK_R2/selected_final_support_r1/rtl/VexiiRiscv.v'),
        CPU_identity_equal=p.sha(BASE/'rtl/VexiiRiscv.v')==p.sha(p.ROUND/'S19_SOC_COREMARK_R2/selected_final_support_r1/rtl/VexiiRiscv.v'),
        RTL_execution_test=False,full74=False,promoted=False))
    print(dict(compiler_oracle=True,frames=frames,submits=submits),flush=True)


def local():
    p.deadline();verify();d=OUT/'local'
    if not d.exists():local_prepare()
    for n,h in p.read(d/'INPUT_MANIFEST.json')['files'].items():assert p.sha(d/n)==h,n
    assert not(d/'RESULT.json').exists();meta=p.read(OUT/'PROGRAM.json');rows=[]
    with p.serial_lease(simulation=True):
        cmds=[('compile',['C:/iverilog/bin/iverilog.exe','-g2012','-s','tb_microprogram','-o',d/'sim.vvp',d/f'{MOD}.sv',d/'tb.sv'])]
        for label,extra in [('positive',[]),('negative_data',['+FAULT_DATA']),('negative_control',['+FAULT_CONTROL'])]:
            cmds.append((label,['C:/iverilog/bin/vvp.exe',d/'sim.vvp',f'+WORDS={meta["metadata"]["words"]}',f'+TRACE={meta["trace_writes"]}',*extra]))
        for label,cmd in cmds:
            r=execute(cmd,d,d/(label+'.log'),timeout=180);text=(d/(label+'.log')).read_text(errors='replace')
            ok=(r['exit_code']!=0 and 'MICROPROGRAM_ORACLE_MISMATCH' in text) if label.startswith('negative') else r['exit_code']==0 and (label=='compile' or 'PASS MICROPROGRAM_LOCAL_ORACLE' in text)
            rows.append(dict(label=label,passed=ok,process=r,log_sha256=p.sha(d/(label+'.log'))))
            if not ok:break
    passed=len(rows)==4 and all(r['passed'] for r in rows)
    p.save(d/'RESULT.json',dict(timestamp=p.now(),passed=passed,steps=rows,source_sha256=p.sha(d/f'{MOD}.sv'),full74=False,promoted=False))
    print(dict(local_pass=passed,steps=rows),flush=True);assert passed


def synth_prepare(unit=False):
    p.deadline();verify();assert p.read(OUT/'local/RESULT.json')['passed']
    d=Path('D:/PDS_builds/V061_20261028')/(OUT.name+('_unit' if unit else '_endpoint'))
    assert not d.exists();(d/'rtl').mkdir(parents=True);(d/'build').mkdir()
    top=MOD if unit else 'p125_graph74_cpu_endpoint'
    if unit:shutil.copyfile(OUT/'rtl'/f'{MOD}.sv',d/'rtl'/f'{MOD}.sv')
    else:
        names=sorted(f.name for f in(p.PARENT/'rtl').glob('*.sv'))+['p125_graph74_cpu_plan.sv',f'{MOD}.sv']
        assert len(names)==len(set(names))==51
        for name in names:
            src=OUT/'rtl'/name
            if not src.is_file():src=BASE/'rtl'/name
            shutil.copyfile(src,d/'rtl'/name)
        for rel in ['silu.mem','rtl/post/cy_exp.mem','rtl/post/cy_sigmoid.mem']:
            for dest_root in [d,d/'build']:
                dest=dest_root/rel;dest.parent.mkdir(exist_ok=True,parents=True);shutil.copyfile(p.PARENT/rel,dest)
    if unit:(d/'module.fdc').write_text('create_clock -name {clk} -period {10} -waveform {0 5} [get_ports {clk}]\n')
    else:shutil.copyfile(p.PARENT/'module.fdc',d/'module.fdc')
    tcl=['set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676','set_option max_threads 4']
    tcl+=['add_design {'+f.as_posix()+'} -library work' for f in sorted((d/'rtl').glob('*.sv'))]
    tcl+=['add_constraint {'+(d/'module.fdc').as_posix()+'}',
        'set_option -options {compiler_directives {SYNTHESIS=1}} [get_filesets design_1]',
        'compile -top_module '+top+' -verilog_standard SystemVerilog -force_to_run',
        'synthesize -ads -fanout_guide 64 -max_path 1000 -nworst 20 -retiming -report_logic_level_distribution','save_project']
    (d/'run.tcl').write_text('\n'.join(tcl)+'\n');shutil.copyfile(__file__,d/'launcher.py')
    p.save(d/'INPUT_MANIFEST.json',dict(timestamp=p.now(),top=top,threads=4,parent=str(BASE),
        parent_endpoint_result=str(parent_evidence()/'ENDPOINT_COMBINED.json'),
        local_result_sha256=p.sha(OUT/'local/RESULT.json'),unit=unit,
        constraint_sha256=p.sha(d/'module.fdc'),
        files={f.relative_to(d).as_posix():p.sha(f) for f in d.rglob('*') if f.is_file()},physical=False))
    return d


def synth(unit=False):
    p.deadline();verify();assert p.read(OUT/'local/RESULT.json')['passed']
    d=Path('D:/PDS_builds/V061_20261028')/(OUT.name+('_unit' if unit else '_endpoint'))
    if not d.exists():synth_prepare(unit)
    m=p.read(d/'INPUT_MANIFEST.json')
    for n,h in m['files'].items():assert p.sha(d/n)==h,n
    assert not(d/'RESULT.json').exists()
    p.save(p.ROUND/'LIVE.json',dict(timestamp=p.now(),stage='S41_unit_synthesis' if unit else 'S41_endpoint_synthesis',current=str(d),active_eda=True))
    try:
        with p.serial_lease():r=execute([p.contract()['required_tools']['pds_shell'],'-work_dir',d/'build','-project_name',d.name,'-file',d/'run.tcl'],d,d/'pds.log',timeout=3600)
        p.save(d/'PROCESS.json',r);log=(d/'pds.log').read_text(errors='replace')
        assert r['exit_code']==0 and not p.re_errors(log) and re.search(r'Executing : synthesize .* successfully\.',log),log[-5000:]
        top=m['top'];snr=d/'build/prj_tasks/syn_1/synthesize'/f'{top}.snr';vm=snr.with_name(top+'_syn.vm')
        from run_job_margin2_compare import paths
        metrics=p.parse_snr(snr)
        result=dict(timestamp=p.now(),stage='post_synthesis_standalone' if unit else 'post_synthesis_integrated_endpoint',
            metrics=metrics,worst_paths=paths(snr)[:30],snr=str(snr),snr_sha256=p.sha(snr),mapped_netlist_sha256=p.sha(vm),
            input_manifest_sha256=p.sha(d/'INPUT_MANIFEST.json'),physical=False,full74=False,promoted=False)
        if not unit:
            from run_promoted_cpu_endpoint_synth import capacity
            result['capacity']=capacity(vm,metrics['apm'])
            parent=p.read(parent_evidence()/'ENDPOINT_COMBINED.json')['metrics']
            result['baseline_metrics']=parent
            result['delta']={k:metrics[k]-parent[k] for k in ['lut','ff','bram36eq','apm']}
        p.save(d/'RESULT.json',result);p.save(OUT/('UNIT_SYNTHESIS.json' if unit else 'ENDPOINT_SYNTHESIS.json'),result)
        print(dict(unit=unit,metrics=metrics,delta=result.get('delta')),flush=True)
    finally:p.save(p.ROUND/'LIVE.json',dict(timestamp=p.now(),stage='S41_synthesis_review',current=str(d),active_eda=False))


def full_prepare():
    p.deadline();verify();assert p.read(OUT/'local/RESULT.json')['passed'];assert not SIM.exists()
    SIM.mkdir();old=p.read(BASE/'INPUT_MANIFEST.json');rows=[];changes=[]
    from run_cpu_plan_nominal74 import windows
    for row in old['inputs']:
        original=windows(row['path']);assert p.sha(original)==row['sha256']
        source=OUT/row['role']/original.name
        if original.name=='tb_graph74.sv':source=OUT/'tb_graph74.sv'
        if not source.is_file():source=original
        dest=SIM/row['role']/original.name;dest.parent.mkdir(exist_ok=True);assert not dest.exists()
        if original.name=='tb_graph74.sv':
            t=source.read_text();at=t.index('\nendmodule')
            upload_observer='''
 // Verification only: measure the one-time upload separately from frame time.
 integer micro_upload_begin=-1,micro_upload_words=0;
 always@(negedge clk)if(rst_n&&ep.seq_error)
  $display("MICROPROGRAM_ERROR pc=%0d state=%0d instruction=%h length=%0d plan_locked=%b plan_complete=%b frame_safe=%b graph_idle=%b reader_idle=%b ui_idle_sync=%b post_done=%b",ep.sequencer.pc,ep.sequencer.state,ep.sequencer.instruction,ep.sequencer.length,ep.cpu_plan_locked,ep.cpu_plan_complete,ep.frame_safe,ep.graph_idle_n,ep.reader_idle_n,ep.idle_sync,ep.post_done);
 always@(posedge clk)if(rst_n&&ep.h_wr_en)begin
  if(ep.h_wr_addr==12'h080&&ep.h_wr_data==1)begin micro_upload_begin=ep.cycles;micro_upload_words=0;end
  if(ep.h_wr_addr==12'h088)micro_upload_words++;
  if(ep.h_wr_addr==12'h080&&ep.h_wr_data==2)begin
   if(micro_upload_begin<0||micro_upload_words!=882)$fatal(1,"MICROPROGRAM_UPLOAD_COVERAGE");
   $display("MICROPROGRAM_UPLOAD NPU_cycles=%0d words=%0d program_bits=%0d",ep.cycles-micro_upload_begin,micro_upload_words,micro_upload_words*36);
  end
 end
'''
            dest.write_text(t[:at]+upload_observer+t[at:])
        else:shutil.copyfile(source,dest)
        if p.sha(dest)!=row['sha256']:changes.append(original.name)
        rows.append(dict(row,path=p.linux_path(dest),sha256=p.sha(dest),previous_sha256=row['sha256'],selected_from=str(source)))
    for role,name in [('rtl',f'{MOD}.sv'),('firmware','npu_program.h')]:
        src=OUT/role/name;dest=SIM/role/name;assert not dest.exists();shutil.copyfile(src,dest)
        rows.append(dict(role=role,path=p.linux_path(dest),sha256=p.sha(dest),selected_from=str(src),new_dependency=True))
    (SIM/'provenance').mkdir(exist_ok=True)
    shutil.copyfile(__file__,SIM/'provenance/microprogram_launcher.py')
    rows.append(dict(role='provenance',path=p.linux_path(SIM/'provenance/microprogram_launcher.py'),sha256=p.sha(SIM/'provenance/microprogram_launcher.py'),new_dependency=True))
    runner=(BASE/'runner.py').read_text()
    metadata='''
replace_once("rec['CPU_window']='start through all CPU submissions/ACKs, final postprocessing and all CPU detection result checks; firmware footer excluded'", "rec['CPU_window']='After one-time program upload: start request through autonomous74, final postprocessing and CPU detection result checks; firmware footer excluded. Hardware start-to-post-done reported separately.'")
replace_once("Selected v0.6.1 low-BRAM CPU125 dispatch of all74", "Selected v0.6.1 unchanged CPU125 uploads one program; autonomous NPU74")
replace_once("m['useful_utilization']=4371456000/(1024*m['cycles'])", "m['program_upload']={k:int(x) for k,x in re.findall(r'(\\\\w+)=(\\\\d+)',next(line for line in txt.splitlines() if line.startswith('MICROPROGRAM_UPLOAD')))};m['useful_utilization']=4371456000/(1024*m['cycles'])")
'''
    runner=one(runner,'exec(compile(source, str(__file__), "exec"), globals())',metadata+'\nexec(compile(source, str(__file__), "exec"), globals())')
    (SIM/'runner.py').write_text(runner)
    # Do not silently borrow an old full74 result or mix array implementations.
    for name in ['P125AdaptiveCompute.sv','bbl_mac2_s8_exact.sv','bbl_mac2_s8_apm.sv','p125_shared_compute4.sv','VexiiRiscv.v','D2elCpuAxi.sv']:
        assert p.sha(SIM/'rtl'/name)==p.sha(BASE/'rtl'/name),name
    for row in old['inputs']:
        if row['role']=='oracle':assert next(r for r in rows if r['role']=='oracle' and Path(r['path']).name==Path(row['path']).name)['sha256']==row['sha256']
    before=p.read(parent_evidence()/'FULL74_REVIEW.json')
    p.save(SIM/'INPUT_MANIFEST.json',dict(old,variant='resource_s41_microprogram_'+OUT.name.rsplit('_',1)[1].lower(),
        inputs=rows,runner_sha256=p.sha(SIM/'runner.py'),baseline_result=before['result'],baseline_result_sha256=before['result_sha256'],
        source_manifest=str(OUT/'INPUT_MANIFEST.json'),source_manifest_sha256=p.sha(OUT/'INPUT_MANIFEST.json'),
        changed_from_S28=changes,independent_oracles_and_DDR_and_CPU_and_bench_unchanged=False,
        numeric_oracle_and_DDR_and_CPU_unchanged=True,firmware_changed_from_S04=True,
        completion_observer_changed=True,scope='Program upload then autonomous74; same actual compiled CPU source, existing MMIO CDC and all original numeric/Fence/datapath oracles. New firmware/observer timing. Nominal only.',
        full74=False,promoted=False))
    print(dict(full_prepared=str(SIM),changed=changes),flush=True)


def full():
    p.deadline();verify()
    if not SIM.exists():full_prepare()
    m=p.read(SIM/'INPUT_MANIFEST.json');from run_cpu_plan_nominal74 import windows
    for r in m['inputs']:assert p.sha(windows(r['path']))==r['sha256']
    assert p.sha(SIM/'runner.py')==m['runner_sha256'];assert not(OUT/'FULL74_LAUNCH.json').exists()
    p.save(p.ROUND/'LIVE.json',dict(timestamp=p.now(),stage='S41_program74_compile_and_run',current=str(SIM),active_eda=True))
    try:
        with p.serial_lease(simulation=True):r=execute(['wsl.exe','-d',p.contract()['wsl_distribution'],'--','python3',p.linux_path(SIM/'runner.py'),'--input-manifest',p.linux_path(SIM/'INPUT_MANIFEST.json')],SIM,SIM/'launcher.log',timeout=3600)
        p.save(OUT/'FULL74_LAUNCH.json',r);assert r['exit_code']==0,r
    finally:p.save(p.ROUND/'LIVE.json',dict(timestamp=p.now(),stage='S41_program74_review',current=str(SIM),active_eda=False))
    full_review()


def full_review():
    m=p.read(SIM/'INPUT_MANIFEST.json')
    matches=[f for f in(p.P125/'results').glob('*_graph74_'+m['variant']+'/RESULT.json') if p.read(f).get('prepared_source_manifest_sha256')==p.sha(SIM/'INPUT_MANIFEST.json')]
    assert len(matches)==1,matches
    f=matches[0];a=p.read(f);b=p.read(Path(m['baseline_result']));assert p.sha(Path(m['baseline_result']))==m['baseline_result_sha256']
    assert a['CPU74_nominal_function_pass'] and a['result']=='pass_nominal_only'
    assert a['independent_oracles']==b['independent_oracles']
    x,y=a['measurements'][0],b['measurements'][0]
    for k in ['ops','conv','raw32','quant','activated','useful','peak','DDR_aw','DDR_b','DDR_ar','detections','verified_bytes','source_oracle_preloaded','arrays']:assert x[k]==y[k],(k,x[k],y[k])
    p.save(OUT/'FULL74_REVIEW.json',dict(timestamp=p.now(),nominal_function_pass=True,result=str(f),result_sha256=p.sha(f),
        measurements=x,baseline_measurements=y,cycle_delta=x['cycles']-y['cycles'],
        exact_performance_nonregression=x['cycles']<=y['cycles'],source_identity_verified=True,
        firmware_changed=True,completion_observer_changed=True,numeric_oracles_DDR_CPU_sources_identical=True,
        multi_frame_datapath_pass=False,multi_frame_control_pass=p.read(OUT/'local/RESULT.json')['passed'],
        scope='One complete nominal74; program upload excluded from reported per-frame window. No stress, physical, board or full multi-frame claim.',promoted=False))
    print(dict(full74_function=True,cycles=x['cycles'],delta=x['cycles']-y['cycles']),flush=True)


if __name__=='__main__':
    ap=argparse.ArgumentParser();ap.add_argument('action',choices=['prepare','compiler_oracle','local','local_prepare','synth','synth_prepare','full_prepare','full','full_review']);ap.add_argument('--revision',default='R1');ap.add_argument('--parent',choices=['S28','S34'],default='S28');ap.add_argument('--unit',action='store_true');a=ap.parse_args()
    assert re.fullmatch(r'R[1-9][0-9]*',a.revision)
    OUT=p.ROUND/('S41_NPU_MICROPROGRAM_'+a.revision);SIM=p.P125/('analysis/RESOURCE_S41_CPU125_FULL74_'+a.revision)
    if a.parent=='S34':
        BASE=p.P125/'analysis/RESOURCE_S34_CPU125_FULL74_R1'
        assert p.read(parent_evidence()/'DECISION_FINAL.json')['selected_for_resource_research']
    globals()[a.action](a.unit) if a.action in ['synth','synth_prepare'] else globals()[a.action]()
