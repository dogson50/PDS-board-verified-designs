"""Run the frozen L2/CoreMark model and emit a small event trace.

The trace is intentionally produced from a testbench-only monitor.  It does
not modify production RTL or firmware and checks the same CRC/cycle oracle as
run_l2_analysis.py.  Set D750_OUTPUT to an empty lab directory before use.
"""
from pathlib import Path
import concurrent.futures, json, re, shutil
from run_baseline import LAB, MS, EXPECTED, command

MONITOR = r'''
integer trace_cycle=0, trace_active=0;
integer trace_start=0, trace_end=0;
integer trace_req_seq=0;
integer trace_req_pending=0;
integer trace_req_cycle=0;
reg [31:0] trace_req_addr=0;
integer trace_req_is_miss=0;
integer trace_req_port=0;
integer trace_fd;
initial trace_fd=$fopen("l2_trace.csv","w");
always @(posedge clk) begin
  trace_cycle=trace_cycle+1;
  if (stats_active && !trace_active) begin
    trace_active=1; trace_start=trace_cycle;
    $fwrite(trace_fd,"event,cycle,seq,port,line_addr,set,tag,latency,arlen,arsize,first_r,last_r\n");
  end
  if (!stats_active && trace_active) begin
    trace_active=0; trace_end=trace_cycle;
    $fwrite(trace_fd,"END,%0d,%0d,,,,,,,,\n",trace_cycle,trace_req_seq);
    $fclose(trace_fd);
  end
  if (stats_active) begin
    if (l2.u_l2_core.req_valid_i && l2.u_l2_core.req_ready_o) begin
      trace_req_pending=1; trace_req_seq=trace_req_seq+1;
      trace_req_cycle=trace_cycle; trace_req_addr=l2.u_l2_core.req_addr_i & 32'hffffffe0;
      trace_req_is_miss=0;
      // l2_axi_unified registers the owner before issuing the line request;
      // upstream AR handshakes may have happened several cycles earlier.
      trace_req_port=l2.line_owner_q;
    end
    if (l2.u_l2_core.miss_event_o) trace_req_is_miss=1;
    if (trace_req_pending && l2.u_l2_core.rsp_valid_o && l2.u_l2_core.rsp_ready_i) begin
      $fwrite(trace_fd,"REQ,%0d,%0d,%0d,%08x,%0d,%08x,%0d,%0d,%0d,%0d,%0d\n",
        trace_req_cycle,trace_req_seq,trace_req_port,trace_req_addr,
        trace_req_addr[14:5],trace_req_addr[31:15],
        trace_cycle-trace_req_cycle,7,2,0,trace_req_is_miss);
      trace_req_pending=0;
    end
    if (l2.u_l2_core.miss_event_o && (m_d_arvalid_o && m_d_arready_i))
      $fwrite(trace_fd,"AXI,%0d,%0d,1,%08x,,,,%0d,%0d,%0d,%0d\n",
        trace_cycle,trace_req_seq,m_d_araddr_o, m_d_arlen_o,m_d_arsize_o,0,0);
  end
end
'''

def run(mode):
    dst = LAB/'l2_trace'/mode
    dst.mkdir(parents=True, exist_ok=False)
    source = LAB/'simulation'/mode
    for p in source.iterdir():
        if p.suffix in ('.v','.sv','.vh','.memh'):
            shutil.copy2(p, dst/p.name)
    tb = dst/'tb_d2el.sv'
    tb.write_text(tb.read_text().replace('endmodule', MONITOR+'\nendmodule'))
    command([MS/'vlib.exe','work'],dst,'vlib')
    files=[dst/n for n in EXPECTED['source_hashes'] if Path(n).suffix in ('.v','.sv')]
    command([MS/'vlog.exe','-quiet','-sv','+incdir+'+str(dst),*files,tb],dst,'vlog')
    text, seconds = command([MS/'vsim.exe','-batch','-modelsimini',MS.parent/'modelsim.ini',
                             '-wlf','nul','work.tb_d2el','+DDR_MODE',
                             '-do','run -all; quit -f'],dst,'vsim')
    original=next(x for x in EXPECTED['runs'] if x['mode']==mode)
    crc={k:re.findall(k+r'\s*:\s*0x([0-9a-fA-F]+)',text) for k in ['seedcrc','crclist','crcmatrix','crcstate','crcfinal']}
    cycles=int(re.findall(r'CM_COUNTERS cycles=([0-9a-fA-F]+)',text)[0],16)
    assert crc==original['crc'] and cycles==original['cycles'] and 'UART:CM_DONE' in text
    result={'mode':mode,'passed':True,'cycles':cycles,'crc':crc,'seconds':seconds,
            'trace':'l2_trace.csv','scope':'testbench-only monitor; frozen RTL and firmware'}
    (dst/'RESULT.json').write_text(json.dumps(result,indent=2))
    print(json.dumps(result),flush=True)
    return result

if __name__=='__main__':
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        result=list(pool.map(run,['performance','validation']))
    (LAB/'l2_trace/RESULT.json').write_text(json.dumps(result,indent=2))
