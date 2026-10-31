`timescale 1ns/1ps
module tb_w0_commit;
 reg clk=0,pclk=0,rst_n=0;
 always #4 clk=~clk;always #7 pclk=~pclk;
 reg v=0,first=0,last=0;reg [31:0]data=0;reg [7:0]bank=0;
 reg inject=0;wire done,error,overflow;
 integer frame=0,completions=0,completion_file;
 video_dma_fixture #(.DELAY(200)) memory(.clk,.rst_n,.pclk,.w0valid(v),.w0first(first),.w0last(last),
  .w0data(data),.w0bank(bank),.w0done(done),.w0error(error),.w0overflow(overflow),
  .inject_read_error(1'b0),.inject_write_error(inject),.cpu_error(1'b0),
  .c1_addr(32'd0),.c1_words(32'd0),.c1_start(1'b0),.c1_valid(1'b0),.c1_data(32'd0),.c1_strb(4'd0),
  .c2_addr(32'd0),.c2_words(32'd0),.c2_start(1'b0),.c2_valid(1'b0),.c2_data(32'd0),.c2_strb(4'd0),
  .cr_addr(32'd0),.cr_words(32'd0),.cr_start(1'b0),.cr_ready(1'b0),
  .nw_req_o(1'b0),.nw_addr_o(32'd0),.nw_beats_o(16'd0),.nw_data_o(256'd0),.nw_strb_o(32'd0),
  .nr_req_o(1'b0),.nr_addr_o(32'd0),.nr_beats_o(16'd0));
 function automatic [31:0] pixel(input integer f,input integer i);
  reg [4:0]r,b;reg [5:0]g;
  begin r=5'(i+f*3);g=6'((i/1280)+f*7);b=5'(i*7+f);
   pixel={8'd0,r,r[4:2],g,g[5:4],b,b[4:2]};end
 endfunction
 function automatic [31:0] crc_byte(input [31:0] old,input [7:0] value);
  reg [31:0] q;begin q=old^value;for(integer k=0;k<8;k=k+1)q=(q>>1)^(q[0]?32'hedb88320:0);crc_byte=q;end
 endfunction
 reg [31:0] crc_expected,crc_actual,p;
 always @(posedge clk)if(rst_n)begin
  if(overflow)$fatal(1,"actual W0 FIFO overflow");
  if(done)begin
   if(memory.b_count!=memory.aw_count||memory.btimer!=0||memory.bvalid)$fatal(1,"W0 commit before final BRESP");
   if(error!==(frame==1))$fatal(1,"whole-frame BRESP error lost frame=%0d",frame);
   completions=completions+1;
  end
 end
 initial begin
  repeat(20)@(negedge clk);rst_n=1;repeat(20)@(negedge pclk);
  for(frame=0;frame<3;frame=frame+1)begin
   bank=8'(frame);inject=frame==1;
   for(integer i=0;i<5120;i=i+1)begin
    @(negedge pclk);v=1;first=i==0;last=i==5119;data=pixel(frame,i);
   end
   @(negedge pclk);v=0;first=0;last=0;
   wait(completions==frame+1);repeat(5)@(negedge clk);
   crc_expected=32'hffffffff;crc_actual=32'hffffffff;
   for(integer i=0;i<5120;i=i+1)begin
    p=pixel(frame,i);
    for(integer b=0;b<4;b=b+1)begin
     if(memory.mem[frame*20480+i*4+b]!==p[b*8+:8])$fatal(1,"W0 DDR byte order/data frame=%0d offset=%0d",frame,i*4+b);
     crc_expected=crc_byte(crc_expected,p[b*8+:8]);
     crc_actual=crc_byte(crc_actual,memory.mem[frame*20480+i*4+b]);
    end
   end
   if(crc_expected!==crc_actual)$fatal(1,"W0 CRC");
   // 8 FDMA descriptors/frame,80 native beats each,16 beats per AXI burst.
   if(memory.aw_count!=(frame+1)*40||memory.b_count!=memory.aw_count)$fatal(1,"W0 transaction coverage aw=%0d b=%0d",memory.aw_count,memory.b_count);
   $display("W0_COMMIT_PASS frame=%0d bank=%0d bytes=20480 crc=%h aw=%0d b=%0d expected_error=%0d",frame,bank,~crc_actual,memory.aw_count,memory.b_count,frame==1);
   repeat(40)@(negedge pclk);
  end
  $display("W0_COMMIT_SUITE_PASS nominal=2 bresp_fault=1 whole_frame_error_sticky=1");
  completion_file=$fopen("qualification.done","w");$fdisplay(completion_file,"W0_COMMIT_SUITE_PASS");$fclose(completion_file);$finish;
 end
 initial begin #1000000;$fatal(1,"W0 bounded watchdog state=%h",memory.u_ddr.O_diag_w0_state);end
endmodule
