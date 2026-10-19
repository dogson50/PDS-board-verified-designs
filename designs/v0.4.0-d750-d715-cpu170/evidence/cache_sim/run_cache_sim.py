"""CPU + native L1 + converters + upstream arbiter + real L2 integration."""
from pathlib import Path
import hashlib,json,re,shutil,subprocess,sys,time
RUNNER_SOURCE=Path(__file__).read_bytes()
R=Path(r'E:/vivado_fpga_projects/cpu_d2el_research')
E=Path(r'E:/PDS_CPU/evidence/D750_D715_HOLD_MARGIN_100_50/cache_sim')
generation=Path(r'E:/vivado_fpga_projects/cpu_d2el_research/soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/d2el')
ddr_mode=True
out=E/sys.argv[1];out.mkdir(exist_ok=False)
scratch=R/'scratch'/'D750_CACHE_L2_SIM_R2'
scratch.mkdir(parents=True,exist_ok=False)
core=generation/'VexiiRiscv.v'
merge=generation/'D2elAxiMerge.v'
wrapper=generation/'D2elCpuAxi.sv'
l2=generation.parent/'cpu/l2/l2_axi_unified.v'
files=[core,merge,wrapper,generation/'d2el_axi64_l2_bridge.sv',l2,
       generation.parent/'cpu/l2/l2_cache_core.v',generation.parent/'cpu/l2/l2_line_axi_bridge.v',
       generation.parent/'soc/soc_cache_regions.vh',generation.parent/'soc/soc_address_map.vh',R/'tests/axi_memory_port.sv']
def parse(p):return re.findall(r'(input|output)\s+(?:wire|reg)\s+(\[[^\]]+\])?\s*(\w+)',p.read_text().split(');',1)[0])
wp,lp=parse(wrapper),parse(l2)
assert len(wp)==72 and len(lp)>150,(len(wp),len(lp))
body=(R/'tests/tb_body.svh').read_text().replace('memory=isolated_AXI_model','memory=real_L2_and_AXI32_SRAM_model')
body=body.replace('reg [7:0] memory [0:65535];',r"""reg [7:0] memory [0:65535];
reg [31:0] ddr_image_words [0:16383];
reg [7:0] ddr_memory [0:16777215];
integer l1i_access_count=0,l1i_miss_count=0;
integer l1d_load_access_count=0,l1d_load_miss_count=0;
integer l2_hit_count=0,l2_miss_count=0,ddr_read_count=0,ddr_write_count=0;
integer stats_active=0;
initial begin
    if($test$plusargs("DDR_MODE")) begin
        $readmemh("ddr_firmware.memh",ddr_image_words);
        for(integer a=0;a<16384;a=a+1)
            for(integer b=0;b<4;b=b+1) ddr_memory[a*4+b]=ddr_image_words[a][8*b+:8];
    end
end
always @(posedge clk) if(!reset) begin
    if(stats_active) begin
        if(dut.core.FetchL1Plugin_logic_events_access) l1i_access_count=l1i_access_count+1;
        if(dut.core.FetchL1Plugin_logic_events_miss) l1i_miss_count=l1i_miss_count+1;
        if(dut.core.LsuL1Plugin_logic_events_loadAccess) l1d_load_access_count=l1d_load_access_count+1;
        if(dut.core.LsuL1Plugin_logic_events_loadMiss) l1d_load_miss_count=l1d_load_miss_count+1;
        if(l2.u_l2_core.hit_event_o) l2_hit_count=l2_hit_count+1;
        if(l2.u_l2_core.miss_event_o) l2_miss_count=l2_miss_count+1;
        if(m_d_arvalid_o && m_d_arready_i && m_d_araddr_o>=32'h84000000 && m_d_araddr_o<32'h85000000) ddr_read_count=ddr_read_count+1;
        if(m_d_awvalid_o && m_d_awready_i && m_d_awaddr_o>=32'h84000000 && m_d_awaddr_o<32'h85000000) ddr_write_count=ddr_write_count+1;
    end
end
""")
body=body.replace('else if(base_addr+k==32\'h10000004)',"else if(base_addr+k>=32'h84000000 && base_addr+k<32'h85000000) read_mem[k*8+:8]=ddr_memory[base_addr+k-32'h84000000];\n            else if(base_addr+k==32'h10000004)")
old_mmio = "else if(base_addr+k==32'h10000000) begin"
stats_text = "$display(" + chr(34) + "CACHE_STATS l1i_access=%0d l1i_miss=%0d l1d_load_access=%0d l1d_load_miss=%0d l2_hits=%0d l2_misses=%0d ddr_reads=%0d ddr_writes=%0d" + chr(34) + ",l1i_access_count,l1i_miss_count,l1d_load_access_count,l1d_load_miss_count,l2_hit_count,l2_miss_count,ddr_read_count,ddr_write_count);"
new_mmio = ("else if(base_addr+k>=32'h84000000 && base_addr+k<32'h85000000) begin\n                ddr_memory[base_addr+k-32'h84000000]=data[k*8+:8];\n            end else if(base_addr+k==32'h10000020) begin\n                if(k==0 && data[7:0]==8'd1) begin stats_active=1; l1i_access_count=0; l1i_miss_count=0; l1d_load_access_count=0; l1d_load_miss_count=0; l2_hit_count=0; l2_miss_count=0; ddr_read_count=0; ddr_write_count=0; end\n                if(k==0 && data[7:0]==8'd2) begin stats_active=0; " + stats_text + " end\n            end else if(base_addr+k>=32'h10000021 && base_addr+k<=32'h10000023) begin\n                // Upper bytes of a 32-bit cache-stat control store are ignored.\n            end else if(base_addr+k==32'h10000000) begin")
body=body.replace(old_mmio,new_mmio)
tb=['`timescale 1ns/1ps','module tb_d2el;']
for d,w,n in lp:
    if n not in ['clk_i','rst_i']:tb.append('wire '+w+' '+n+';')
tb.append(body)
con=[];used=set()
for d,w,n in wp:
    if n in ['clk','reset']:v=n
    elif n in ['rdtime','timer_irq','software_irq','external_irq']:v="'0"
    else:
        v='s_'+n+('_i' if d=='output' else '_o');used.add(v)
    con.append(f'.{n}({v})')
tb.append('D2elCpuAxi dut('+','.join(con)+');')
for d,w,n in lp:
    if d=='input' and ((n.startswith('s_') and n not in used) or n.startswith('maint_')):
        tb.append(f"assign {n}='0;")
con=[f'.{n}('+({'clk_i':'clk','rst_i':'reset'}.get(n,n))+')' for d,w,n in lp]
tb.append('l2_axi_unified #(.CACHE_MIN(32\'h84000000),.CACHE_MAX(32\'h8fffffff)) l2('+','.join(con)+');')
model_ports={}
for ch,fs in {'ar':['valid','ready','addr','id','len','size','burst'],'r':['valid','ready','data','id','resp','last'],
              'aw':['valid','ready','addr','id','len','size','burst'],'w':['valid','ready','data','strb','last'],'b':['valid','ready','id','resp']}.items():
    for f in fs:model_ports[ch+f]=ch+f
model_outputs={'arready','rvalid','rdata','rid','rresp','rlast','awready','wready','bvalid','bid','bresp'}
for owner in ['i','d']:
    con=['.clk(clk)','.reset(reset)']
    for p in model_ports:
        n=f'm_{owner}_'+p+('_i' if p in model_outputs else '_o')
        con.append(f'.{p}({n})')
    tb.append(f'd2el_axi_memory_port #(.DW(32),.IDW(4)) ram_{owner}('+','.join(con)+');')
tb.append('endmodule')
(out/'tb_d2el.sv').write_text('\n'.join(tb)+'\n')
for p in files:shutil.copy2(p,out/p.name)
definitions=[n for p in files if p.suffix in ['.v','.sv'] for n in re.findall(r'^\s*module\s+(\w+)',p.read_text(),re.M)]
assert len(definitions)==len(set(definitions)), 'Generated module namespace collision'
ms=Path('D:/modeltech64_2020.4/win64')
can=E/'firmware'
firmware_root=can
stages=[];results=[];passed=False
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def dump(p,v):p.write_text(json.dumps(v,indent=2)+'\n')
def run(n,cmd,folder):
    t=time.monotonic()
    with (folder/(n+'.log')).open('w') as log:
        p=subprocess.run(list(map(str,cmd)),cwd=scratch,stdout=log,stderr=subprocess.STDOUT,timeout=900)
    txt=(folder/(n+'.log')).read_text(errors='replace')
    stages.append(dict(name=n,command=list(map(str,cmd)),exit_code=p.returncode,seconds=time.monotonic()-t))
    dump(out/'STAGES.json',stages)
    if p.returncode or '** Error' in txt or '** Fatal' in txt:raise RuntimeError(txt[-7000:])
    return txt
try:
    run('vlib',[ms/'vlib.exe','work'],out)
    run('vlog',[ms/'vlog.exe','-quiet','-sv','+incdir+'+str(out),*[out/p.name for p in files if p.suffix in ['.v','.sv']],out/'tb_d2el.sv'],out)
    for mode in ['performance','validation']:
        dst=out/mode;dst.mkdir()
        for f in ['coremark.elf','firmware.memh','BUILD.json']:shutil.copy2(firmware_root/mode/f,dst/f)
        assert sha(dst/'coremark.elf')==json.loads((dst/'BUILD.json').read_text())['elf_sha256']
        if ddr_mode:
            shutil.copy2(dst/'firmware.memh',scratch/'ddr_firmware.memh')
            boot=[0]*16384;boot[0x2000//4]=0x840002b7;boot[0x2004//4]=0x00028067
            (dst/'boot_stub.memh').write_text(''.join(f'{v:08x}\n' for v in boot))
            shutil.copy2(dst/'boot_stub.memh',scratch/'firmware.memh')
        else:shutil.copy2(dst/'firmware.memh',scratch/'firmware.memh')
        txt=run('vsim',[ms/'vsim.exe','-batch','-modelsimini',ms.parent/'modelsim.ini','-wlf','nul','work.tb_d2el',*(['+DDR_MODE'] if ddr_mode else []),'-do','run -all; quit -f'],dst)
        crc={k:re.findall(k+r'\s*:\s*0x([0-9a-fA-F]+)',txt) for k in ['seedcrc','crclist','crcmatrix','crcstate','crcfinal']}
        expected={'performance': {'seedcrc':['e9f5'],'crclist':['e714'],'crcmatrix':['1fd7'],'crcstate':['8e3a'],'crcfinal':['fcaf']}, 'validation': {'seedcrc':['18f2'],'crclist':['e3c1'],'crcmatrix':['0747'],'crcstate':['8d84'],'crcfinal':['c64e']}}[mode]
        ctr=re.findall(r'CM_COUNTERS cycles=([0-9a-fA-F]+) retired_bracket=([0-9a-fA-F]+)',txt)
        assert len(ctr)==1 and 'UART:CM_DONE' in txt and crc==expected
        cycles,retired=map(lambda x:int(x,16),ctr[0])
        stats=re.findall(r'CACHE_STATS l1i_access=(\d+) l1i_miss=(\d+) l1d_load_access=(\d+) l1d_load_miss=(\d+) l2_hits=(\d+) l2_misses=(\d+) ddr_reads=(\d+) ddr_writes=(\d+)',txt)
        assert len(stats)==1, txt[-4000:]
        l1i_access,l1i_miss,l1d_load_access,l1d_load_miss,hits,misses,ddr_reads,ddr_writes=map(int,stats[0])
        assert l1i_access>=l1i_miss and l1d_load_access>=l1d_load_miss and hits+misses>0
        if ddr_mode:assert hits>0 and misses>0 and ddr_reads>0, 'Private DDR workload did not exercise L2'
        rates=dict(l1i_hit_rate=(l1i_access-l1i_miss)/l1i_access if l1i_access else None, l1d_load_hit_rate=(l1d_load_access-l1d_load_miss)/l1d_load_access if l1d_load_access else None, l2_hit_rate=hits/(hits+misses), l2_lookups=hits+misses)
        result=dict(passed=True,mode=mode,iterations=10,cycles=cycles,retired_bracket=retired,aligned_ipc=None,
                    coremark_per_mhz=1e7/cycles,crc=crc,elf_sha256=sha(dst/'coremark.elf'),
                    scope='CPU/native L1 + line bridges + upstream AXI merge + real patched L2 + AXI32 SRAM/UART models',
                    program_location='private DDR 0x84000000 via L2, with AXI memory model' if ddr_mode else 'Boot SRAM; Boot bypasses L2',
                    l1_counters_timed_window=dict(i_access=l1i_access,i_miss=l1i_miss,d_load_access=l1d_load_access,d_load_miss=l1d_load_miss),
                    l2_counters_timed_window=dict(hits=hits,misses=misses,ddr_reads=ddr_reads,ddr_writes=ddr_writes),
                    cache_hit_rates=rates,
                    official_long_test=False,board_verified=False,routed_timing_verified=False)
        dump(dst/'RESULT.json',result);results.append(result);print(json.dumps(result),flush=True)
    passed=True
finally:
    dump(out/'RESULT.json',dict(passed=passed,runs=results,stages=stages,manifest={p.name:sha(out/p.name) for p in files}))
    (out/'RUNNER.py').write_bytes(RUNNER_SOURCE)
