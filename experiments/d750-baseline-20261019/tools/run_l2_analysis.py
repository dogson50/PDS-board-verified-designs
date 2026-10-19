from pathlib import Path
import concurrent.futures, json, re, shutil
from run_baseline import LAB, MS, EXPECTED, command
# Run baseline first, using the same output and ModelSim environment variables.

MONITOR=r'''
integer probe_cycle=0, probe_begin=0, probe_latency=0;
integer probe_active=0, probe_busy=0, probe_hit_n=0, probe_miss_n=0;
integer probe_hit_sum=0, probe_miss_sum=0, probe_hit_max=0, probe_miss_max=0;
integer probe_hit_min=999999, probe_miss_min=999999, probe_unique=0, probe_repeat=0;
integer probe_i_wait=0,probe_d_wait=0;
reg probe_was_active=0,probe_pending=0,probe_is_miss=0;
reg probe_ip=0,probe_dp=0;
reg [31:0] probe_addr;
bit probe_seen[bit [31:0]];
always @(posedge clk) begin
  probe_cycle=probe_cycle+1;
  if (reset) begin probe_ip=0;probe_dp=0;end
  else begin
    if(s_i_arvalid_i && s_i_arready_o) probe_ip=1;
    if(s_d_arvalid_i && s_d_arready_o) probe_dp=1;
    if(s_i_rvalid_o && s_i_rready_i && s_i_rlast_o) probe_ip=0;
    if(s_d_rvalid_o && s_d_rready_i && s_d_rlast_o) probe_dp=0;
    if(stats_active) begin
      probe_active=probe_active+1;
      if(l2.u_l2_core.busy_o) probe_busy=probe_busy+1;
      if(probe_ip) probe_i_wait=probe_i_wait+1;
      if(probe_dp) probe_d_wait=probe_d_wait+1;
      if(l2.u_l2_core.req_valid_i && l2.u_l2_core.req_ready_o) begin
        probe_begin=probe_cycle;probe_addr=l2.u_l2_core.req_addr_i & 32'hffffffe0;
        probe_pending=1;probe_is_miss=0;
      end
      if(l2.u_l2_core.miss_event_o) begin
        probe_is_miss=1;
        if(probe_seen.exists(probe_addr)) probe_repeat=probe_repeat+1;
        else begin probe_seen[probe_addr]=1;probe_unique=probe_unique+1;end
      end
      if(probe_pending && l2.u_l2_core.rsp_valid_o && l2.u_l2_core.rsp_ready_i) begin
        probe_latency=probe_cycle-probe_begin;
        if(probe_is_miss) begin
          probe_miss_n=probe_miss_n+1;probe_miss_sum=probe_miss_sum+probe_latency;
          if(probe_latency>probe_miss_max)probe_miss_max=probe_latency;
          if(probe_latency<probe_miss_min)probe_miss_min=probe_latency;
        end else begin
          probe_hit_n=probe_hit_n+1;probe_hit_sum=probe_hit_sum+probe_latency;
          if(probe_latency>probe_hit_max)probe_hit_max=probe_latency;
          if(probe_latency<probe_hit_min)probe_hit_min=probe_latency;
        end
        probe_pending=0;
      end
    end
    if(probe_was_active && !stats_active)
      $display("L2_PROBE active=%0d busy=%0d hit_n=%0d hit_sum=%0d hit_min=%0d hit_max=%0d miss_n=%0d miss_sum=%0d miss_min=%0d miss_max=%0d unique_miss_lines=%0d repeat_misses=%0d i_pending_cycles=%0d d_pending_cycles=%0d",probe_active,probe_busy,probe_hit_n,probe_hit_sum,probe_hit_min,probe_hit_max,probe_miss_n,probe_miss_sum,probe_miss_min,probe_miss_max,probe_unique,probe_repeat,probe_i_wait,probe_d_wait);
    probe_was_active=stats_active;
  end
end
'''

def run(case):
    mode,delay=case;dst=LAB/'l2_analysis'/f'{mode}_delay{delay}';dst.mkdir(parents=True,exist_ok=False)
    source=LAB/'simulation'/mode
    for p in source.iterdir():
        if p.suffix in ('.v','.sv','.vh','.memh'):shutil.copy2(p,dst/p.name)
    tb=dst/'tb_d2el.sv';tb.write_text(tb.read_text().replace('endmodule',MONITOR+'\nendmodule'))
    if delay!=2:
        mem=dst/'axi_memory_port.sv';text=mem.read_text();old='wait_cycles<=READ_DELAY;'
        assert text.count(old)==1
        mem.write_text(text.replace(old,f"wait_cycles<=(araddr>=32'h84000000 && araddr<32'h85000000) ? {delay} : READ_DELAY;"))
    command([MS/'vlib.exe','work'],dst,'vlib')
    files=[dst/n for n in EXPECTED['source_hashes'] if Path(n).suffix in ('.v','.sv')]
    command([MS/'vlog.exe','-quiet','-sv','+incdir+'+str(dst),*files,tb],dst,'vlog')
    text,seconds=command([MS/'vsim.exe','-batch','-modelsimini',MS.parent/'modelsim.ini','-wlf','nul','work.tb_d2el','+DDR_MODE','-do','run -all; quit -f'],dst,'vsim')
    crc={k:re.findall(k+r'\s*:\s*0x([0-9a-fA-F]+)',text) for k in ['seedcrc','crclist','crcmatrix','crcstate','crcfinal']}
    original=next(x for x in EXPECTED['runs'] if x['mode']==mode)
    assert crc==original['crc'] and 'UART:CM_DONE' in text
    cycles=int(re.findall(r'CM_COUNTERS cycles=([0-9a-fA-F]+)',text)[0],16)
    probe=dict((k,int(v)) for k,v in re.findall(r'(\w+)=(\d+)',re.findall(r'L2_PROBE (.+)',text)[0]))
    result=dict(mode=mode,ddr_first_beat_delay=delay,passed=True,cycles=cycles,delta_cycles=cycles-original['cycles'],probe=probe,seconds=seconds,crc=crc)
    if delay==2:assert cycles==original['cycles'],'Instrumentation changed cycle count'
    (dst/'RESULT.json').write_text(json.dumps(result,indent=2));print(json.dumps(result),flush=True)
    return result

if __name__=='__main__':
    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
        results=list(pool.map(run,[(m,d) for m in ['performance','validation'] for d in [2,12]]))
    (LAB/'l2_analysis/RESULT.json').write_text(json.dumps(results,indent=2))
