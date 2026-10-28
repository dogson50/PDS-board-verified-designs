`timescale 1ns/1ps
module tb_p125_c10_dma;
  reg clk=0,rst_n=0,nw_req=0,nr_req=0;
  always #4 clk=~clk;
  wire nw_grant,nw_take,nw_done,nw_error,pending,nr_grant,nr_valid,nr_done,nr_error;
  reg [255:0] nw_data=0;
  wire [255:0] nr_data;
  shared_dma_fixture #(.DELAY(23)) ddr(.clk,.rst_n,
    .inject_read_error(1'b0),.inject_write_error(1'b0),.cpu_error(1'b0),
    .c1_addr(32'd0),.c1_words(32'd0),.c1_start(1'b0),.c1_valid(1'b0),.c1_data(32'd0),.c1_strb(4'd0),.c1_ready(),.c1_done(),.c1_error(),
    .c2_addr(32'd0),.c2_words(32'd0),.c2_start(1'b0),.c2_valid(1'b0),.c2_data(32'd0),.c2_strb(4'd0),.c2_ready(),.c2_done(),.c2_error(),
    .cr_addr(32'd0),.cr_words(32'd0),.cr_start(1'b0),.cr_ready(1'b1),.cr_data(),.cr_valid(),.cr_last(),
    .nw_req_o(nw_req),.nw_grant_i(nw_grant),.nw_addr_o(32'h10020000),.nw_beats_o(16'd128),.nw_data_o(nw_data),
    .nw_strb_o(32'hffffffff),.nw_take_i(nw_take),.nw_done_i(nw_done),.nw_error_i(nw_error),.nw_pending_b_i(pending),
    .nr_req_o(nr_req),.nr_grant_i(nr_grant),.nr_addr_o(32'h10020800),.nr_beats_o(16'd64),.nr_data_i(nr_data),
    .nr_valid_i(nr_valid),.nr_done_i(nr_done),.nr_error_i(nr_error));
  function automatic [255:0] pattern(input integer beat);
    for(integer lane=0;lane<8;lane++)pattern[lane*32+:32]=32'hb17e0000+beat*8+lane;
  endfunction
  integer received=0;
  reg read_done=0;
  always@(posedge clk)if(rst_n)begin
    if(nr_valid)begin
      if(nr_error||nr_data!==pattern(64+received))$fatal(1,"64-beat shared read mismatch beat=%0d",received);
      received<=received+1;
    end
    if(nr_done)read_done<=1;
  end
  initial begin
    repeat(10)@(negedge clk);rst_n=1;
    repeat(10)@(negedge clk);nw_req=1;
    do @(posedge clk);while(!nw_grant);
    @(negedge clk);nw_req=0;
    for(integer beat=0;beat<128;beat++)begin
      nw_data=pattern(beat);
      do @(posedge clk);while(!nw_take);
      if(nw_done)$fatal(1,"Write completed before all data/B responses");
      @(negedge clk);
    end
    wait(nw_done);if(nw_error)$fatal(1,"Write error");
    repeat(5)@(negedge clk);nr_req=1;
    do @(posedge clk);while(!nr_grant);
    @(negedge clk);nr_req=0;
    wait(read_done);@(negedge clk);
    if(received!=64||ddr.npu_aw_count!=8||ddr.b_count!=8||ddr.npu_ar_count!=4)
      $fatal(1,"Burst split/completion count mismatch beats=%0d aw=%0d b=%0d ar=%0d",received,ddr.npu_aw_count,ddr.b_count,ddr.npu_ar_count);
    $display("P125_C10_SHARED_DMA_PASS write128_read64_axi16_backpressure_delayed_b");$finish;
  end
  initial begin #2000000;$fatal(1,"Shared DMA timeout");end
endmodule
