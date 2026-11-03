`timescale 1ns/1ps
module tb_async_osd;
 reg nclk=0,pclk=0,rst_n=0,wr=0,boundary=0;
 always #10 nclk=~nclk;
 always #7 pclk=~pclk;
 reg [11:0]addr=0,rd_addr=12'h700;
 reg [31:0]data=0,video_id=4,now_ms=1000;
 reg video_valid=1;reg [10:0]x=32,y=30;
 wire [31:0]read_data,id,age,generation;
 wire [23:0]rgb;wire error,de,hs,vs;
 integer fd;
 vision_detection_osd #(.ASYNC_VIDEO(1),.MAX_AGE_MS(100)) dut(
  .nclk,.nrst_n(rst_n),.pclk,.prst_n(rst_n),.video_sequence_valid(video_valid),.video_sequence(video_id),
  .time_gray((now_ms>>1)^now_ms),.cfg_wr(wr),.cfg_addr(addr),.cfg_data(data),
  .cfg_rd_addr(rd_addr),.cfg_rd_data(read_data),.frame_boundary(boundary),
  .pixel_x(x),.pixel_y(y),.de_i(1'b1),.hs_i(1'b0),.vs_i(1'b0),.rgb_i(24'h123456),
  .de_o(de),.hs_o(hs),.vs_o(vs),.rgb_o(rgb),.displayed_frame_id(id),.display_age(age),
  .display_generation(generation),.protocol_error(error));
 task cfg(input [11:0]a,input [31:0]v);
  begin @(negedge nclk);wr=1;addr=a;data=v;@(negedge nclk);wr=0;end
 endtask
 task ack;
  reg [31:0]saved;
  begin
   saved=video_id;video_valid=0;video_id=32'hdeadbeef;
   repeat(4)@(negedge pclk);boundary=1;@(negedge pclk);boundary=0;
   repeat(5)@(negedge nclk);
   video_id=saved;video_valid=1;
  end
 endtask
 task check(input bit green);
  begin repeat(5)@(negedge pclk);
   if(rgb!==(green?24'h20ff40:24'h123456)||error)$fatal(1,"OSD freshness/render mismatch");
  end
 endtask
 initial begin
  #100;rst_n=1;
  @(negedge pclk);x=0;y=0;@(negedge pclk);x=32;y=30;
  cfg(12'h700,1);cfg(12'h704,5);cfg(12'h720,950);cfg(12'h708,1);
  cfg(12'h70c,0);cfg(12'h724,32'h00079c40); // class7, confidence40000: not a Face label.
  cfg(12'h710,16);cfg(12'h714,150);cfg(12'h718,80);cfg(12'h71c,200);cfg(12'h700,2);ack();
  if(id!=5||generation!=1)$fatal(1,"OSD identity/generation");
  rd_addr=12'h734;#1;
  if(read_data!=32'h00079c40)$fatal(1,"class/confidence lost across ACK");
  rd_addr=12'h738;#1;if(read_data!=1000)$fatal(1,"ACK time snapshot");
  rd_addr=12'h73c;#1;if(read_data!=4)$fatal(1,"ACK video identity");
  rd_addr=12'h740;#1;if(read_data!=1)$fatal(1,"ACK scan count");
  rd_addr=12'h744;#1;if(read_data!=1)$fatal(1,"ACK update count");
  check(0);video_id=5;check(1);video_id=8;check(1);
  now_ms=1051;check(0); // expired from source time, not from result delivery.
  cfg(12'h700,1);cfg(12'h704,8);cfg(12'h720,1051);cfg(12'h708,0);cfg(12'h700,2);ack();
  if(generation!=2||id!=8)$fatal(1,"empty-result ACK");
  check(0);
  // Modular milliseconds wrap is valid for a bounded age interval.
  now_ms=32'hfffffff0;
  cfg(12'h700,1);cfg(12'h704,9);cfg(12'h720,32'hffffffe0);cfg(12'h708,1);
  cfg(12'h70c,0);cfg(12'h724,32'h00009c40);cfg(12'h710,16);cfg(12'h714,150);
  cfg(12'h718,80);cfg(12'h71c,200);cfg(12'h700,2);ack();
  video_id=9;now_ms=10;check(1);now_ms=100;check(0);
  // A truncated record cannot replace the last acknowledged detection set.
  cfg(12'h700,1);cfg(12'h704,10);cfg(12'h708,1);
  cfg(12'h710,16);cfg(12'h714,150);cfg(12'h718,80);cfg(12'h71c,200);cfg(12'h700,2);
  if(!error||generation!=3||dut.busy)$fatal(1,"incomplete metadata commit accepted");
  $display("ASYNC_OSD_PASS bbox=1 class_confidence_preserved=1 source_sequence=1 generation=3 timestamp=1 future_hidden=1 expired=1 empty_clear=1 timer_wrap=1");
  fd=$fopen("qualification.done","w");$fwrite(fd,"PASS\n");$fclose(fd);$finish;
 end
 initial begin #100000;$fatal(1,"OSD timeout");end
endmodule
