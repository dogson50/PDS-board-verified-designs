`timescale 1ns/1ps
module tb_p125_c10_mmio;
  reg clk=0,npu_clk=0,rst_n=0,npu_rst_n=0;
  always #4 clk=~clk;
  always #10 npu_clk=~npu_clk;
  reg wv=0,rr=0,rv=0,wr=0;
  reg [11:0] wa=0,ra=0;
  reg [31:0] wd=0;
  wire wready,wrsp,rready,rrsp,irq,nw_req,nr_req,error;
  wire [31:0] rd,nr_addr;
  wire [15:0] nr_beats;
  p125_graph74_cpu_endpoint dut(
    .clk,.rst_n,.npu_clk,.npu_rst_n,
    .wr_valid_i(wv),.wr_ready_o(wready),.wr_addr_i(wa),.wr_data_i(wd),
    .wr_rsp_valid_o(wrsp),.wr_rsp_ready_i(wr),
    .rd_valid_i(rv),.rd_ready_o(rready),.rd_addr_i(ra),.rd_data_o(rd),
    .rd_rsp_valid_o(rrsp),.rd_rsp_ready_i(rr),.irq_o(irq),
    .nw_req_o(nw_req),.nw_grant_i(1'b0),.nw_addr_o(),.nw_beats_o(),
    .nw_data_o(),.nw_strb_o(),.nw_take_i(1'b0),.nw_done_i(1'b0),
    .nw_error_i(1'b0),.nw_pending_b_i(1'b0),
    .nr_req_o(nr_req),.nr_grant_i(1'b0),.nr_addr_o(nr_addr),.nr_beats_o(nr_beats),
    .nr_data_i(256'd0),.nr_valid_i(1'b0),.nr_done_i(1'b0),.nr_error_i(1'b0),
    .op0_visible(),.op1_visible(),.protocol_error(error),.useful_products(),.products());

  task automatic reset_link;
    @(negedge clk);rst_n=0;npu_rst_n=0;
    repeat(12) @(negedge clk);
    rst_n=1;
    @(negedge npu_clk);npu_rst_n=1;
    repeat(16) @(negedge clk);
  endtask

  task automatic read_word(input [11:0] address,output [31:0] value);
    @(negedge clk);ra=address;rv=1;
    do @(posedge clk);while(!rready);
    @(negedge clk);rv=0;
    wait(rrsp);value=rd;
    repeat(5) begin @(negedge clk);if(!rrsp||rd!==value)$fatal(1,"Read response changed under backpressure");end
    rr=1;@(negedge clk);rr=0;
  endtask

  task automatic write_word(input [11:0] address,input [31:0] value);
    @(negedge clk);wa=address;wd=value;wv=1;
    do @(posedge clk);while(!wready);
    @(negedge clk);wv=0;
    wait(wrsp);
    repeat(5) begin @(negedge clk);if(!wrsp)$fatal(1,"Write response lost under backpressure");end
    wr=1;@(negedge clk);wr=0;
  endtask

  reg [31:0] value;
  reg [31:0] held_addr;
  reg [15:0] held_beats;
  initial begin
    reset_link();
    read_word(0,value);if(value!==32'h50313700)$fatal(1,"Wrong C10 identity");
    read_word(4,value);if(value[3]||value[0]||irq)$fatal(1,"Unexpected startup state");
    write_word(8,32'hdeadbeef);
    repeat(16) @(negedge clk);
    read_word(4,value);if(!value[3]||!irq)$fatal(1,"Invalid command did not assert synchronized error IRQ");
    if(nr_req||nw_req)$fatal(1,"Invalid command generated DDR traffic");
    reset_link();
    read_word(4,value);if(value[3]||value[0]||irq)$fatal(1,"Reset did not clear control/IRQ");
    write_word(8,1);
    wait(nr_req);
    held_addr=nr_addr;held_beats=nr_beats;
    if(nr_addr[31:28]!=1||nr_addr[4:0]!=0||nr_beats==0||nr_beats>64)
      $fatal(1,"Invalid C10 shared-DDR request");
    repeat(20) begin
      @(negedge clk);
      if(!nr_req||nr_addr!==held_addr||nr_beats!==held_beats)$fatal(1,"NR command changed before grant");
    end
    reset_link();
    if(nr_req||nw_req||irq)$fatal(1,"Reset did not flush the stalled request");
    read_word(0,value);if(value!==32'h50313700)$fatal(1,"Identity lost after abort/reset");
    $display("P125_C10_MMIO_CDC_PASS cpu=125MHz npu=50MHz");$finish;
  end
  initial begin #2000000;$fatal(1,"MMIO/CDC timeout");end
endmodule
