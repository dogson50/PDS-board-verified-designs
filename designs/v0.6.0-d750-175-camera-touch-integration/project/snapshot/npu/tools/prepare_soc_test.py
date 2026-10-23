from pathlib import Path
import re
r=Path(__file__).resolve().parents[2]
raw=(r/'npu/integration/npu_soc_endpoint.sv').read_text()
raw=raw[raw.index(' output wire nw_req_o'):raw.index('\n);')]
rawnames=list(dict.fromkeys(re.findall(r'\b(n[wr]_\w+_[io])\b',raw)))
rawdecl=re.sub(r'\b(?:input|output) wire','wire',raw)
rawdecl=re.sub(r',\s*(?=wire)', ';\n',rawdecl).strip().rstrip(',')+';'
periph=(r/'snapshot/source/soc/soc_peripheral_subsystem.v').read_text()
hdr=periph[periph.index(') (')+3:periph.index('\n);')];hdr=re.sub(r'//[^\n]*','',hdr)
ports=re.findall(r'\b(input|output|inout)\s+wire\s+(\[[^\]]+\])?\s*(\w+)',hdr)
dec=[];con={};ctrl=[]
for dr,width,n in ports:
 if n.startswith('s_'):
  dec.append(('reg' if dr=='input' else 'wire')+' '+width+' '+n+('=0' if dr=='input' else '')+';');con[n]=n
 elif n.startswith('npu_'):
  dec.append('wire '+width+' '+n+';');con[n]=n;ctrl.append(n)
con.update({'clk_i':'ui_clk','rst_i':'!rst_n','uart_tx_ready_i':"1'b1",'uart_rxd_i':"1'b1"})
text='''`timescale 1ns/1ps
module tb_npu_soc;
 parameter N_HALF=10,U_HALF=2.5,DELAY=37;
 reg ui_clk=0,npu_clk=0,rst_n=0;
 always #(U_HALF)ui_clk=~ui_clk;
 initial begin #1.3;forever #(N_HALF)npu_clk=~npu_clk;end
'''+rawdecl+'\n'+'\n'.join(dec)+'''
 wire irq;
 soc_peripheral_subsystem #(.ENABLE_NPU(1),.SD_CLOCK_HZ(200000000)) periph(
'''+',\n'.join('.'+n+'('+con.get(n,"32'd0" if dr=='input' else '')+')' for dr,w,n in ports)+''');
 npu_soc_endpoint ep(
 .clk(ui_clk),.rst_n(rst_n),.npu_clk(npu_clk),.npu_rst_n(rst_n),
 .wr_valid_i(npu_wr_valid_o),.wr_ready_o(npu_wr_ready_i),.wr_addr_i(npu_wr_addr_o),.wr_data_i(npu_wr_data_o),
 .wr_rsp_valid_o(npu_wr_rsp_valid_i),.wr_rsp_ready_i(npu_wr_rsp_ready_o),
 .rd_valid_i(npu_rd_valid_o),.rd_ready_o(npu_rd_ready_i),.rd_addr_i(npu_rd_addr_o),.rd_data_o(npu_rd_data_i),
 .rd_rsp_valid_o(npu_rd_rsp_valid_i),.rd_rsp_ready_i(npu_rd_rsp_ready_o),.irq_o(irq),
'''+',\n'.join('.'+n+'('+n+')' for n in rawnames)+''');
 reg inject_read_error=0,inject_write_error=0;
 shared_dma_fixture #(.DELAY(DELAY)) ram(
 .clk(ui_clk),.rst_n(rst_n),.inject_read_error(inject_read_error),.inject_write_error(inject_write_error),.cpu_error(1'b0),
 .c1_addr(32'd0),.c1_words(32'd0),.c1_data(32'd0),.c1_strb(4'd0),.c1_start(1'b0),.c1_valid(1'b0),
 .c2_addr(32'd0),.c2_words(32'd0),.c2_data(32'd0),.c2_strb(4'd0),.c2_start(1'b0),.c2_valid(1'b0),
 .cr_addr(32'd0),.cr_words(32'd0),.cr_start(1'b0),.cr_ready(1'b1),
'''+',\n'.join('.'+n+'('+n+')' for n in rawnames)+''');
 integer writes=0,reads=0,nwrites=0,nreads=0,checks=0;
 always @(posedge npu_clk)if(rst_n)begin
  if(ep.n_wr_en)nwrites<=nwrites+1;
  if(ep.n_rd_en)nreads<=nreads+1;
 end
 task automatic aw(input [31:0]a);
  begin @(negedge ui_clk);s_awaddr_i=a;s_awid_i=4'ha;s_awvalid_i=1;
   do @(posedge ui_clk);while(!s_awready_o);@(negedge ui_clk);s_awvalid_i=0;end
 endtask
 task automatic wd(input [31:0]d,input [3:0]strb);
  begin @(negedge ui_clk);s_wdata_i=d;s_wstrb_i=strb;s_wvalid_i=1;
   do @(posedge ui_clk);while(!s_wready_o);@(negedge ui_clk);s_wvalid_i=0;end
 endtask
 task automatic axi_write(input [31:0]a,d,input [3:0]strb,input [1:0]resp);
  reg [5:0]saved;
  begin
   if(writes%2)begin wd(d,strb);repeat(3)@(negedge ui_clk);aw(a);end
   else begin aw(a);repeat(4)@(negedge ui_clk);wd(d,strb);end
   wait(s_bvalid_o);@(negedge ui_clk);
   if(s_bresp_o!==resp||s_bid_o!==4'ha)$fatal(1,"AXI B a=%h resp=%h",a,s_bresp_o);
   saved={s_bid_o,s_bresp_o};repeat(4)begin @(negedge ui_clk);if(!s_bvalid_o||{s_bid_o,s_bresp_o}!==saved)$fatal(1,"B unstable");end
   s_bready_i=1;@(negedge ui_clk);s_bready_i=0;writes=writes+1;
  end
 endtask
 task automatic axi_read(input [31:0]a,output [31:0]d,input [1:0]resp);
  reg [38:0]saved;
  begin
   @(negedge ui_clk);s_araddr_i=a;s_arid_i=4'h9;s_arvalid_i=1;
   do @(posedge ui_clk);while(!s_arready_o);@(negedge ui_clk);s_arvalid_i=0;
   wait(s_rvalid_o);@(negedge ui_clk);d=s_rdata_o;
   if(s_rresp_o!==resp||s_rid_o!==4'h9||s_rlast_o!==1)$fatal(1,"AXI R a=%h",a);
   saved={s_rid_o,s_rresp_o,s_rlast_o,s_rdata_o};
   repeat(5)begin @(negedge ui_clk);if(!s_rvalid_o||{s_rid_o,s_rresp_o,s_rlast_o,s_rdata_o}!==saved)$fatal(1,"R unstable");end
   s_rready_i=1;@(negedge ui_clk);s_rready_i=0;reads=reads+1;
  end
 endtask
 task automatic cw(input [11:0]a,input [31:0]d);
  axi_write(32'h10003000+{20'd0,a},d,15,0);
 endtask
 task automatic cr(input [11:0]a,output [31:0]d);
  axi_read(32'h10003000+{20'd0,a},d,0);
 endtask
 reg start_background=0;
 task automatic native(input integer channels,source,dest,status);
  integer count;reg [31:0] d;
  begin
   cw('h204,source);cw('h208,dest);cw('h20c,16);cw('h214,channels);cw('h218,3);cw('h200,1);
   if(start_background)begin cw('h084,'h6008);cw('h088,131);cw('h080,1);end
   count=0;d=0;
   while(!d[1]&&count<3000)begin cr('h200,d);count=count+1;end
   if(!d[1]||d[3:2]!=status)$fatal(1,"native completion got=%h expected=%d",d,status);
   if(!ep.dma_fenced_i||ram.btimer||ram.bvalid||ram.wactive)$fatal(1,"native completion before fence");
   repeat(9)@(negedge ui_clk);if(!irq)$fatal(1,"IRQ not held");
   cw('h200,2);repeat(20)@(negedge ui_clk);if(irq)$fatal(1,"IRQ failed to clear");
  end
 endtask
 integer i,j,wc0,rc0,side0;reg [31:0] d;
 initial begin
  s_awsize_i=2;s_awburst_i=1;s_wlast_i=1;s_arsize_i=2;s_arburst_i=1;
  for(i=0;i<1048576;i=i+1)ram.mem[i]=8'h5a;
  for(i=0;i<16;i=i+1)ram.mem['h108+i]=8'h81+i*7;
  repeat(8)@(negedge npu_clk);rst_n=1;repeat(8)@(negedge npu_clk);
  cr(0,d);if(d!==32'h4e505532)$fatal(1,"ID mismatch %h",d);
  cw('h204,'h108);side0=nwrites;
  axi_write('h10003204,'hdeadcafe,1,2);cr('h204,d);
  if(d!=='h108||nwrites!=side0)$fatal(1,"partial write caused side effect");
  axi_read('h10013000,d,3);
  axi_write('h10002000,'h5a,15,0);axi_read('h10002000,d,0);
  if(d!=='h5a)$fatal(1,"LED regression");
  $display("PASS MMIO address decode, partial write rejection, independent AW/W, ID and stalled responses");
  for(j=1;j<=16;j=j+1)begin
   native(j,'h108,'h2008,0);
   for(i=0;i<j*16;i=i+1)begin
    if(ram.mem['h2008+i]!==((i%16==0)?ram.mem['h108+i/16]:8'h00))$fatal(1,"vector golden ch=%0d i=%0d",j,i);
    checks=checks+1;
   end
   if(ram.mem['h2007]!==8'h5a||ram.mem['h2008+j*16]!==8'h5a)$fatal(1,"native byte guards");
   for(i=0;i<512;i=i+1)ram.mem['h2000+i]=8'h5a;
  end
  $display("PASS real PF26 native tensor, 16 channel counts, relocated shared DDR and guards");
  wc0=ram.aw_count;inject_read_error=1;native(8,'h108,'h2008,2);inject_read_error=0;
  if(ram.aw_count!=wc0)$fatal(1,"read error caused a write");
  inject_write_error=1;native(8,'h108,'h2008,2);inject_write_error=0;
  native(8,'h108,'h2008,0);
  rc0=ram.ar_count;wc0=ram.aw_count;native(17,'h108,'h2008,3);
  if(ram.ar_count!=rc0||ram.aw_count!=wc0)$fatal(1,"invalid shape accessed DDR");
  start_background=1;native(8,'h108,'h2008,0);start_background=0;
  for(j=0;j<131;j=j+1)for(i=0;i<8;i=i+1)
   if(ram.mem['h6008+j*8+i]!==((64'h51a7000000000000+j)>>(i*8)&255))$fatal(1,"public background payload");
  $display("PASS real NPU error propagation, recovery, background writer and fence");
  cw('h110,1);repeat(50)@(negedge ui_clk);side0=nreads;
  cr('h120,d);if(!d[31]||d[1:0]==0)$fatal(1,"raw rejection mailbox");
  repeat(50)@(negedge ui_clk);
  if(irq||nreads!=side0+1)$fatal(1,"mailbox read side effect repeated or IRQ stayed high");
  if(nwrites<100||nreads<30||ram.npu_ar_count<18||ram.npu_aw_count<18)$fatal(1,"vacuous integration");
  $display("NPU_SOC_PASS checks=%0d axi_writes=%0d axi_reads=%0d npu_writes=%0d npu_reads=%0d DDR_R=%0d DDR_W=%0d",checks,writes,reads,nwrites,nreads,ram.ar_count,ram.aw_count);
  $finish;
 end
 initial begin #10000000;$fatal(1,"integration timeout native=%h dma_rs=%d dma_ws=%d",ep.u_npu.u_engine.native_ctrl,ep.u_dma.rs,ep.u_dma.ws);end
endmodule
'''
text=text.replace('ep.u_npu.u_engine.native_ctrl','ep.u_npu.u_engine.native_busy')
(r/'npu/tests/tb_npu_soc.sv').write_text(text)
# Portable simulation sources; explicit PF26 production list.
sources=(r/'npu/npu_sources.f').read_text().splitlines()
sources += ['npu/integration/'+n for n in ['npu_shared_dma.sv','npu_mmio_cdc.sv','npu_soc_endpoint.sv']]
sources += [str(p.relative_to(r)).replace('\\','/') for d in ['ddr','sd','uart','cdc'] for p in (r/'snapshot/source'/d).glob('*.v')]
sources += ['snapshot/source/soc/soc_peripheral_subsystem.v','snapshot/source/soc/sd_dma_axis_writer.v','snapshot/source/ethernet/async_fifo_gray.v','npu/tests/shared_dma_fixture.sv']
(r/'npu/tests/soc_sources.f').write_text('\n'.join(sources)+'\n')
print('SoC native testcase generated')
