`timescale 1ns/1ps
module tb_control;
`ifndef VERILATOR
 GTP_GRS GRS_INST(.GRS_N(1'b1));
`endif
 reg clk=0,npu_clk=0,rst_n=0,npu_rst_n=0;
 always #4 clk=~clk;
 always #10 npu_clk=~npu_clk;
 reg wv=0,rv=0;reg[11:0]wa=0,ra=0;reg[31:0]wd=0;integer donefile;
 wire wr,rr,bv,dv;wire[31:0]data;wire error,op0,op1,irq;
 p125_graph74_cpu_endpoint dut(.clk(clk),.npu_clk(npu_clk),.rst_n(rst_n),.npu_rst_n(npu_rst_n),
  .wr_valid_i(wv),.wr_ready_o(wr),.wr_addr_i(wa),.wr_data_i(wd),.wr_rsp_valid_o(bv),.wr_rsp_ready_i(1'b1),
  .rd_valid_i(rv),.rd_ready_o(rr),.rd_addr_i(ra),.rd_rsp_valid_o(dv),.rd_rsp_ready_i(1'b1),.rd_data_o(data),.irq_o(irq),
  .nw_grant_i(1'b0),.nw_take_i(1'b0),.nw_done_i(1'b0),.nw_error_i(1'b0),.nw_pending_b_i(1'b0),
  .nr_grant_i(1'b0),.nr_data_i(256'd0),.nr_valid_i(1'b0),.nr_done_i(1'b0),.nr_error_i(1'b0),
  .op0_visible(op0),.op1_visible(op1),.protocol_error(error));
 task reset_all;begin
  @(negedge clk);rst_n=0;npu_rst_n=0;wv=0;rv=0;
  repeat(12)@(negedge clk);rst_n=1;npu_rst_n=1;repeat(12)@(negedge clk);
 end endtask
 task read_check(input[11:0]addr,input[31:0]expected);begin
  @(negedge clk);ra=addr;rv=1;@(posedge clk);while(!rr)@(posedge clk);
  @(negedge clk);rv=0;while(!dv)@(negedge clk);
  if(data!==expected)$fatal(1,"MMIO_READ addr=%h actual=%h expected=%h",addr,data,expected);
  @(negedge clk);
 end endtask
 task write_reg(input[11:0]addr,input[31:0]value);begin
  @(negedge clk);wa=addr;wd=value;wv=1;@(posedge clk);while(!wr)@(posedge clk);
  @(negedge clk);wv=0;while(!bv)@(negedge clk);@(negedge clk);
 end endtask
 task rejected;begin
  repeat(20)@(negedge clk);
  if(!error||op0||op1||!irq)$fatal(1,"CONTROL_FAIL_CLOSED error=%b op0=%b op1=%b irq=%b",error,op0,op1,irq);
 end endtask
 initial begin
  reset_all();read_check(0,32'h50313701);read_check('h40,256);read_check(4,0);
  write_reg(8,4);rejected();$display("NATIVE_CONTROL_INVALID_SUBMIT_PASS");
  reset_all();write_reg(8,1);repeat(20)@(negedge clk);
  if(error||op0||op1)$fatal(1,"controller published op without real DDR");
  read_check(4,1);write_reg(8,1);rejected();$display("NATIVE_CONTROL_RESTART_REJECT_PASS");
  reset_all();write_reg(8,8);rejected();$display("NATIVE_CONTROL_INVALID_ACK_PASS");
  reset_all();read_check(4,0);$display("NATIVE_CONTROL_RESET_PASS");
  $display("NATIVE_CONTROL_PASS cases=4");
  donefile=$fopen("qualification.done","w");$fdisplay(donefile,"NATIVE_CONTROL_PASS");$fclose(donefile);$finish;
 end
 initial begin #200000;$fatal(1,"CONTROL_TIMEOUT");end
endmodule
