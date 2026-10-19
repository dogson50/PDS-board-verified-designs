"""Isolated AXI beat-spacing experiment with real handshake traces and CRC checks.

Run after run_baseline.py, using the same D750_OUTPUT. Production RTL is unchanged.
Only DDR read responses in the laboratory memory model change for interval=1.
"""
from pathlib import Path
import concurrent.futures, csv, hashlib, json, re, shutil
from collections import Counter
from run_baseline import LAB, MS, EXPECTED, command, sha
from run_l2_analysis import MONITOR

TRACE = r'''
integer ft_cycle=0, ft_seq=0, ft_phase=0, ft_req_phase=0;
integer ft_start=0, ft_pending=0, ft_miss=0, ft_port=0, ft_write=0;
integer ft_ar=-1, ft_first=-1, ft_last=-1, ft_beats=0, ft_len=-1;
integer ft_size=-1, ft_blocked=0, ft_fd;
reg [31:0] ft_addr=0;
reg ft_rblocked=0;
reg [38:0] ft_saved_r=0;
initial begin
  ft_fd=$fopen("fill_trace.csv","w");
  $fwrite(ft_fd,"seq,phase,request_cycle,port,write,address,miss,response_cycle,ar_cycle,first_r_cycle,last_r_cycle,beats,arlen,arsize,backpressure_cycles\n");
end
always @(posedge clk) begin
  ft_cycle=ft_cycle+1;
  if(!reset) begin
    if(stats_active) ft_phase=1;
    else if(ft_phase==1) ft_phase=2;
    if(ft_rblocked && (!m_d_rvalid_i ||
       {m_d_rdata_i,m_d_rid_i,m_d_rresp_i,m_d_rlast_i} !== ft_saved_r))
       $fatal(1,"AXI R payload changed under backpressure");
    ft_rblocked=m_d_rvalid_i && !m_d_rready_o;
    ft_saved_r={m_d_rdata_i,m_d_rid_i,m_d_rresp_i,m_d_rlast_i};
    if(l2.u_l2_core.req_valid_i && l2.u_l2_core.req_ready_o) begin
      if(ft_pending) $fatal(1,"unexpected overlapping L2 request");
      ft_seq=ft_seq+1;ft_pending=1;ft_start=ft_cycle;ft_req_phase=ft_phase;
      ft_addr=l2.u_l2_core.req_addr_i;ft_write=l2.u_l2_core.req_write_i;
      ft_port=l2.line_owner_q;ft_miss=0;ft_ar=-1;ft_first=-1;ft_last=-1;
      ft_beats=0;ft_len=-1;ft_size=-1;ft_blocked=0;
    end
    if(ft_pending) begin
      if(l2.u_l2_core.miss_event_o) ft_miss=1;
      if(m_d_arvalid_o && m_d_arready_i &&
         m_d_araddr_o>=32'h84000000 && m_d_araddr_o<32'h85000000) begin
        if(ft_ar!=-1) $fatal(1,"multiple AXI read bursts per L2 request");
        ft_ar=ft_cycle;ft_len=m_d_arlen_o;ft_size=m_d_arsize_o;
        if((m_d_araddr_o & 32'hffffffe0)!=(ft_addr & 32'hffffffe0))
          $fatal(1,"AXI/L2 line address mismatch");
      end
      if(ft_ar!=-1 && ft_last==-1) begin
        if(m_d_rvalid_i && !m_d_rready_o) ft_blocked=ft_blocked+1;
        if(m_d_rvalid_i && m_d_rready_o) begin
          if(ft_first==-1) ft_first=ft_cycle;
          ft_beats=ft_beats+1;
          if(m_d_rlast_i !== (ft_beats==ft_len+1)) $fatal(1,"bad RLAST");
          if(m_d_rlast_i) ft_last=ft_cycle;
        end
      end
      if(l2.u_l2_core.rsp_valid_o && l2.u_l2_core.rsp_ready_i) begin
        $fwrite(ft_fd,"%0d,%0d,%0d,%0d,%0d,%08x,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d\n",
          ft_seq,ft_req_phase,ft_start,ft_port,ft_write,ft_addr,ft_miss,ft_cycle,
          ft_ar,ft_first,ft_last,ft_beats,ft_len,ft_size,ft_blocked);
        ft_pending=0;
      end
    end
  end
end
final $fclose(ft_fd);
'''

def analyze(path, interval):
    rows=list(csv.DictReader(path.open()))
    rows=[{k:int(v,16) if k=='address' else int(v) for k,v in r.items()} for r in rows]
    timed=[r for r in rows if r['phase']==1]
    misses=[r for r in timed if r['miss']]
    bursts=[r for r in timed if r['ar_cycle']>=0]
    for r in bursts:
        assert r['beats']==8 and r['arlen']==7 and r['arsize']==2
        assert r['last_r_cycle']-r['first_r_cycle']==7*interval
    warm={r['address']&~31 for r in rows if r['phase']==0}
    def hist(key, data=timed):return dict(Counter(str(r[key]) for r in data))
    def delta(a,b):return dict(Counter(str(r[a]-r[b]) for r in bursts))
    lines=[r['address']&~31 for r in misses]
    return dict(rows=len(rows),warm_requests=sum(r['phase']==0 for r in rows),
                timed_requests=len(timed),timed_misses=len(misses),unique_miss_lines=len(set(lines)),
                miss_lines_previously_requested=len(set(lines)&warm),
                adjacent_miss_pairs=sum(b-a==32 for a,b in zip(lines,lines[1:])),
                miss_port_histogram=hist('port',misses),request_port_histogram=hist('port'),
                request_byte_offset_histogram=dict(Counter(str(r['address']&31) for r in timed)),
                # L2-visible offsets are not the CPU's critical load/fetch word.
                axi_bursts=len(bursts),ar_to_first_cycles=delta('first_r_cycle','ar_cycle'),
                first_to_last_cycles=delta('last_r_cycle','first_r_cycle'),
                last_to_l2_response_cycles=delta('response_cycle','last_r_cycle'),
                l2_request_to_ar_cycles=delta('ar_cycle','request_cycle'),
                backpressure_cycles=sum(r['backpressure_cycles'] for r in bursts))

def run(case):
    mode,interval=case
    dst=LAB/'axi_fill'/f'{mode}_beat{interval}'
    dst.mkdir(parents=True,exist_ok=False)
    source=LAB/'simulation'/mode
    # Verify all original RTL/model bytes before instrumentation.
    for name,expected in EXPECTED['source_hashes'].items():
        assert sha(source/name)==expected, name
    for p in source.iterdir():
        if p.suffix in ('.v','.sv','.vh','.memh'):shutil.copy2(p,dst/p.name)
    tb=dst/'tb_d2el.sv'
    assert sha(tb)==EXPECTED['testbench_sha256']
    s=tb.read_text();assert s.count('endmodule')==1
    tb.write_text(s.replace('endmodule',MONITOR+'\n'+TRACE+'\nendmodule'))
    if interval==1:
        mem=dst/'axi_memory_port.sv';s=mem.read_text()
        old='else begin rn<=rn-1; if(rb==1) ra<=ra+(1<<rs); end'
        new='''else begin
                rn<=rn-1; if(rb==1) ra<=ra+(1<<rs);
                if(ra>=32'h84000000 && ra<32'h85000000) begin
                    rvalid<=1; rlast<=rn==1;
                    rdata<=tb_d2el.read_mem(rb==1 ? ra+(1<<rs) : ra, DW/8);
                end
            end'''
        assert s.count(old)==1
        mem.write_text(s.replace(old,new))
    (dst/'INPUTS.json').write_text(json.dumps({p.name:sha(p) for p in dst.iterdir() if p.is_file()},indent=2))
    command([MS/'vlib.exe','work'],dst,'vlib')
    files=[dst/n for n in EXPECTED['source_hashes'] if Path(n).suffix in ('.v','.sv')]
    command([MS/'vlog.exe','-quiet','-sv','+incdir+'+str(dst),*files,tb],dst,'vlog')
    text,seconds=command([MS/'vsim.exe','-batch','-modelsimini',MS.parent/'modelsim.ini',
                        '-wlf','nul','work.tb_d2el','+DDR_MODE','-do','run -all; quit -f'],dst,'vsim')
    original=next(x for x in EXPECTED['runs'] if x['mode']==mode)
    crc={k:re.findall(k+r'\s*:\s*0x([0-9a-fA-F]+)',text) for k in original['crc']}
    assert crc==original['crc'] and 'UART:CM_DONE' in text
    cycles=int(re.findall(r'CM_COUNTERS cycles=([0-9a-fA-F]+)',text)[0],16)
    if interval==2:assert cycles==original['cycles']
    probe={k:int(v) for k,v in re.findall(r'(\w+)=(\d+)',re.findall(r'L2_PROBE (.+)',text)[0])}
    trace=analyze(dst/'fill_trace.csv',interval)
    assert trace['timed_misses']==probe['miss_n']
    assert trace['timed_requests']==probe['miss_n']+probe['hit_n']
    result=dict(mode=mode,beat_interval=interval,passed=True,cycles=cycles,
                delta_cycles=cycles-original['cycles'],crc=crc,probe=probe,trace=trace,seconds=seconds,
                scope='behavioral DDR AXI; unchanged CPU/L1/L2 RTL; not physical DDR or early restart')
    (dst/'RESULT.json').write_text(json.dumps(result,indent=2))
    print(json.dumps(result),flush=True)
    return result

if __name__=='__main__':
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        result=list(pool.map(run,[(m,i) for i in [2,1] for m in ['performance','validation']]))
    (LAB/'axi_fill/RESULT.json').write_text(json.dumps(result,indent=2))
