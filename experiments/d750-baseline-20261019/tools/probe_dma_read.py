"""Measure the frozen production AXI/DMA read adapter, including R backpressure."""
from pathlib import Path
import json, re, zipfile
from run_baseline import LAB, MS, RELEASE, command, sha

TB=r'''
`timescale 1ns/1ps
module tb_adapter;
reg clk=0;always #5 clk=~clk;
reg reset=1, arvalid=0, rready=0, tvalid=0;
reg [31:0] tdata=0;
reg tlast=0;
wire arready,rvalid,rlast,tready,start;
wire [31:0] rdata,addr,words;
wire [3:0] rid;
wire [1:0] rresp;
axi32_dma_read_adapter dut(.clk_i(clk),.rst_i(reset),
 .cpu_arvalid_i(arvalid),.cpu_arready_o(arready),.cpu_araddr_i(32'h84000000),
 .cpu_arid_i(4'd3),.cpu_arlen_i(8'd7),.cpu_arsize_i(3'd2),.cpu_arburst_i(2'b01),
 .cpu_rvalid_o(rvalid),.cpu_rready_i(rready),.cpu_rdata_o(rdata),
 .cpu_rresp_o(rresp),.cpu_rid_o(rid),.cpu_rlast_o(rlast),
 .dma_addr_base_o(addr),.dma_filesize_o(words),.dma_read_start_o(start),
 .dma_tvalid_i(tvalid),.dma_tready_o(tready),.dma_tdata_i(tdata),.dma_tlast_i(tlast));
integer cycle=0,case_id=0,sent=0,received=0,first_r=0,last_r=0;
integer first_t=0,last_t=0,blocked_cycles=0;
reg stalled=0;
reg [38:0] saved;
always @(posedge clk) begin
 cycle=cycle+1;
 if(!reset) begin
  if(stalled && (!rvalid || {rdata,rid,rresp,rlast}!==saved)) $fatal(1,"unstable R");
  stalled=rvalid && !rready;saved={rdata,rid,rresp,rlast};
  if(stalled)blocked_cycles=blocked_cycles+1;
  if(tvalid && tready)begin
   if(sent==0)first_t=cycle;
   last_t=cycle;sent=sent+1;
  end
  if(rvalid && rready)begin
   if(rdata!==32'h12340000+received || rid!==3 || rresp!==0 || rlast!==(received==7))
    $fatal(1,"bad response");
   if(received==0)first_r=cycle;
   last_r=cycle;received=received+1;
  end
 end else stalled=0;
end
initial begin
 for(case_id=0;case_id<2;case_id=case_id+1)begin
  reset=1;arvalid=0;tvalid=0;rready=0;
  repeat(3)@(negedge clk);
  sent=0;received=0;blocked_cycles=0;reset=0;
  arvalid=1;rready=1;
  @(negedge clk);arvalid=0;
  if(addr!==32'h04000000 || words!==8 || !start) $fatal(1,"bad DMA command");
  while(received<8)begin
   tvalid=(sent<8);tdata=32'h12340000+sent;tlast=(sent==7);
   rready=(case_id==0)||(cycle%5>=2);
   @(negedge clk);
  end
  tvalid=0;
  if(sent!=8) $fatal(1,"bad transfer count");
  if(case_id==0 && (last_r-first_r!=14 || last_t-first_t!=14)) $fatal(1,"unexpected throughput");
  if(case_id==1 && blocked_cycles==0) $fatal(1,"backpressure untested");
  $display("DMA_PROBE case=%0d sent=%0d received=%0d first_t=%0d last_t=%0d first_r=%0d last_r=%0d blocked=%0d",case_id,sent,received,first_t,last_t,first_r,last_r,blocked_cycles);
 end
 $display("DMA_PROBE_PASS");$finish;
end
initial begin #100000;$fatal(1,"timeout");end
endmodule
'''

if __name__=='__main__':
    dst=LAB/'dma_read_probe';dst.mkdir(parents=True,exist_ok=False)
    with zipfile.ZipFile(RELEASE/'archives/frozen_source.zip') as z:
        data=z.read('snapshot/source/soc/axi32_dma_axis_adapter.v')
    rtl=dst/'axi32_dma_axis_adapter.v';rtl.write_bytes(data)
    tb=dst/'tb_adapter.sv';tb.write_text(TB)
    command([MS/'vlib.exe','work'],dst,'vlib')
    command([MS/'vlog.exe','-quiet','-sv',rtl,tb],dst,'vlog')
    text,seconds=command([MS/'vsim.exe','-batch','-modelsimini',MS.parent/'modelsim.ini',
        '-wlf','nul','work.tb_adapter','-do','run -all; quit -f'],dst,'vsim')
    assert 'DMA_PROBE_PASS' in text
    rows=[{k:int(v) for k,v in re.findall(r'(\w+)=(\d+)',s)} for s in re.findall(r'DMA_PROBE (.+)',text)]
    assert len(rows)==2
    result=dict(passed=True,cases=rows,rtl_sha256=sha(rtl),tb_sha256=sha(tb),seconds=seconds,
                scope='production read-adapter only; ideal AXIS source; aligned 8-beat reads; no DDR PHY')
    (dst/'RESULT.json').write_text(json.dumps(result,indent=2));print(json.dumps(result,indent=2))
