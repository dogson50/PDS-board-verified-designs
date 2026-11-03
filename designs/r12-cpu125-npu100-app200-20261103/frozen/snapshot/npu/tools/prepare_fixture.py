from pathlib import Path
import re
r=Path(__file__).resolve().parents[2];t=r/'npu/tests'
dma=(r/'snapshot/source/ddr/DMA4DDR_ctrl_v1.v').read_text()
hdr=dma[dma.index(') (')+3:dma.index('    );')]
hdr=re.sub(r'//[^\n]*','',hdr)
ports=re.findall(r'\b(input|output)\s+(?:wire\s+|reg\s+)?(?:\[[^\]]+\]\s*)?(\w+)',hdr)
raw=(r/'npu/integration/npu_soc_endpoint.sv').read_text()
raw=raw[raw.index(' output wire nw_req_o'):raw.index('\n);')]
# Reverse endpoint raw port directions for the shared DMA fixture.
raw=re.sub(r'\b(input|output)\b',lambda m:'output' if m[0]=='input' else 'input',raw)
decl='''`timescale 1ns/1ps
module shared_dma_fixture #(parameter DELAY=23)(
 input wire clk,rst_n,input wire inject_read_error,inject_write_error,
 input wire cpu_error,
 input wire [31:0] c1_addr,c1_words,input wire c1_start,c1_valid,
 input wire [31:0] c1_data,input wire [3:0] c1_strb,
 output wire c1_ready,c1_done,c1_error,
 input wire [31:0] c2_addr,c2_words,input wire c2_start,c2_valid,
 input wire [31:0] c2_data,input wire [3:0] c2_strb,
 output wire c2_ready,c2_done,c2_error,
 input wire [31:0] cr_addr,cr_words,input wire cr_start,cr_ready,
 output wire [31:0] cr_data,output wire cr_valid,cr_last,
'''+raw+'''
);
 wire [29:0] awaddr,araddr;
 wire [7:0] awid,arid,awlen,arlen;
 wire [2:0] awsize,arsize;wire [1:0] awburst,arburst;
 wire awvalid,arvalid,wvalid,wlast,bready,rready;
 reg awready=0,arready=0,wready=0,bvalid=0,rvalid=0,rlast=0;
 reg [1:0] bresp=0,rresp=0;
 wire [255:0] wdata;wire [31:0] wstrb;reg [255:0] rdata=0;
 reg [7:0] mem[0:1048575];
 integer cycles=0,aw_count=0,ar_count=0,npu_aw_count=0,npu_ar_count=0,b_count=0;
 integer waddr=0,wremaining=0,raddr=0,rremaining=0,btimer=0;
 integer i,k;reg wactive=0,ractive=0;reg wbad=0,rbad=0;
 integer grants=0,npu_grants=0,legacy_grants=0;
 reg [10:0] waited=0;integer grant_wait[0:10];integer max_wait=0;
 initial for(i=0;i<11;i=i+1)grant_wait[i]=0;
 DMA4DDR_ctrl_v1 #(.ENABLE_NPU(1),.ENABLE_VSYNC(0),
  .ENABLE_W0(0),.ENABLE_W3(0),.ENABLE_R0(0),.ENABLE_R1(0),.ENABLE_R4(0),
  .W1_BUFDEPTH(256),.W2_BUFDEPTH(256),.R2_BUFDEPTH(256),.R3_BUFDEPTH(256)) u_ddr(
'''
con={
'I_ui_clk':'clk','I_ui_rstn':'rst_n','sys_rst_n':'rst_n','M_AXI_ACLK':'clk','M_AXI_ARESETn':'rst_n',
}
for i in [1,2]:
 for port,signal in {'addr_base':'addr','filesize':'words','write_start':'start'}.items():con[f'W{i}_{port}']=f'c{i}_{signal}'
 for port,signal in {'wclk':'clk','tvalid':f'c{i}_valid','tdata':f'c{i}_data','tstrb':f'c{i}_strb'}.items():con[f'I_W{i}_{port}']=signal
 for port in ['tready','done','error']:con[f'O_W{i}_{port}']=f'c{i}_'+port.removeprefix('t')
con.update({'R2_addr_base':'cr_addr','R2_filesize':'cr_words','R2_read_start':'cr_start','I_R2_rclk':'clk',
 'I_R2_tready':'cr_ready','O_R2_tdata':'cr_data','O_R2_tvalid':'cr_valid','O_R2_tlast':'cr_last'})
for p in ['awid','awaddr','awlen','awsize','awburst','awvalid','awready','wdata','wstrb','wlast','wvalid','wready',
 'bresp','bvalid','bready','arid','araddr','arlen','arsize','arburst','arvalid','arready','rdata','rresp','rlast','rvalid','rready']:
 con['M_AXI_'+p.upper()]=p
con['M_AXI_BID']="8'd0";con['M_AXI_RID']="8'd0"
for dr,p in ports:
 if re.match(r'[IO]_N[WR]_',p):
  n=p[2:].lower();con[p]=n+('_o' if dr=='input' else '_i')
decl+=',\n'.join(' .'+p+'('+con.get(p,"'0" if dr=='input' else '')+')' for dr,p in ports)+');\n'
decl+='''
 // A byte-addressed independent AXI RAM. AW/W, R and delayed B all stall.
 // The physical address remains checked; only storage indexing is sparse.
 always @(posedge clk)begin
  cycles<=cycles+1;
  if(!rst_n)begin
   awready<=0;arready<=0;wready<=0;bvalid<=0;rvalid<=0;rlast<=0;
   wactive<=0;ractive<=0;btimer<=0;wremaining<=0;rremaining<=0;
  end else begin
   awready<=!wactive&&!bvalid&&btimer==0&&(cycles%5!=1);
   arready<=!ractive&&!rvalid&&(cycles%7!=2);
   wready<=wactive&&(cycles%4!=1);
   if(u_ddr.WR_S==0 && u_ddr.arb_valid)begin
    grants<=grants+1;
    if(u_ddr.arb_choice>=9)npu_grants<=npu_grants+1;else legacy_grants<=legacy_grants+1;
    for(k=0;k<11;k=k+1)begin
     if(!u_ddr.arb_requests[k] || u_ddr.arb_choice==k)grant_wait[k]=0;
     else begin
      grant_wait[k]=grant_wait[k]+1;
      if(grant_wait[k]>max_wait)max_wait=grant_wait[k];
      if(grant_wait[k]>10)$fatal(1,"round robin starvation client=%0d",k);
     end
    end
   end
   if(awvalid&&awready)begin
    if(wactive)$fatal(1,"AW while write busy");
    if(awaddr[4:0]!=0 || awsize!=5 || awburst!=1 || (awaddr[11:0]+(awlen+1)*32)>4096)$fatal(1,"bad AW shape");
    wactive<=1;awready<=0;waddr<=awaddr&20'hfffff;wremaining<=awlen+1;
    aw_count<=aw_count+1;wbad<=(awaddr[29:28]==1)?inject_write_error:cpu_error;
    if(awaddr[29:28]==1)npu_aw_count<=npu_aw_count+1;
   end
   if(wvalid&&wready)begin
    if(!wactive || wlast!=(wremaining==1))$fatal(1,"bad W owner/last");
    for(k=0;k<32;k=k+1)if(wstrb[k])mem[(waddr+k)&20'hfffff]<=wdata[k*8+:8];
    waddr<=waddr+32;wremaining<=wremaining-1;
    if(wremaining==1)begin wactive<=0;wready<=0;btimer<=DELAY;bresp<=wbad?2:0;end
   end
   if(btimer>0)begin
    btimer<=btimer-1;if(btimer==1)bvalid<=1;
   end
   if(bvalid&&bready)begin bvalid<=0;b_count<=b_count+1;end
   if(arvalid&&arready)begin
    if(ractive)$fatal(1,"AR while read busy");
    if(araddr[4:0]!=0 || arsize!=5 || arburst!=1 || (araddr[11:0]+(arlen+1)*32)>4096)$fatal(1,"bad AR shape");
    ractive<=1;arready<=0;raddr<=araddr&20'hfffff;rremaining<=arlen+1;
    ar_count<=ar_count+1;rbad<=inject_read_error&&(araddr[29:28]==1);
    if(araddr[29:28]==1)npu_ar_count<=npu_ar_count+1;
   end
   if(rvalid&&rready)begin
    rvalid<=0;raddr<=raddr+32;rremaining<=rremaining-1;
    if(rremaining==1)ractive<=0;
   end
   if(ractive&&!rvalid&&(cycles%3!=1))begin
    rvalid<=1;rlast<=(rremaining==1);rresp<=rbad?2:0;
    for(k=0;k<32;k=k+1)rdata[k*8+:8]<=mem[(raddr+k)&20'hfffff];
   end
  end
 end
endmodule
'''
(t/'shared_dma_fixture.sv').write_text(decl)
print('fixture ports',len(ports))
