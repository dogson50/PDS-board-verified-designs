`timescale 1ns/1ps
module tb_detection_osd;
 reg nclk=0,pclk=0,nrst_n=0,prst_n=0;
 always #10 nclk=~nclk;always #7 pclk=~pclk;
 reg cfg_wr=0;reg [11:0]cfg_addr=0,cfg_rd_addr=0;reg [31:0]cfg_data=0;
 wire [31:0] cfg_rd_data;
 reg frame_boundary=0;reg [10:0]pixel_x=0,pixel_y=0;
 reg de_i=0,hs_i=0,vs_i=0;reg [23:0]rgb_i=24'h123456;
 wire de_o,hs_o,vs_o,error;wire [23:0]rgb_o;
 wire [31:0] id,age,generation;
 integer completion_file,green_count=0;
 vision_detection_osd dut(.nclk,.nrst_n,.pclk,.prst_n,.cfg_wr,.cfg_addr,.cfg_data,.cfg_rd_addr,.cfg_rd_data,
  .frame_boundary,.pixel_x,.pixel_y,.de_i,.hs_i,.vs_i,.rgb_i,.de_o,.hs_o,.vs_o,.rgb_o,
  .displayed_frame_id(id),.display_age(age),.display_generation(generation),.protocol_error(error));
 task automatic wr(input [11:0] a,input [31:0] d);
  begin @(negedge nclk);cfg_wr=1;cfg_addr=a;cfg_data=d;@(negedge nclk);cfg_wr=0;end
 endtask
 task automatic boundary;
  begin repeat(4)@(negedge pclk);frame_boundary=1;@(negedge pclk);frame_boundary=0;end
 endtask
 task automatic reset_all;
  begin nrst_n=0;prst_n=0;cfg_wr=0;repeat(5)@(negedge nclk);nrst_n=1;prst_n=1;repeat(5)@(negedge nclk);end
 endtask
 task automatic check_pixel(input integer x,input integer y,input integer green);
  begin
   @(negedge pclk);pixel_x=11'(x);pixel_y=11'(y);de_i=1;hs_i=x[0];vs_i=y[0];
   @(negedge pclk);
   if(!de_o||hs_o!==hs_i||vs_o!==vs_i||rgb_o!==(green?24'h20ff40:rgb_i))$fatal(1,"OSD pixel %0d/%0d rgb=%h",x,y,rgb_o);
   if(green)green_count=green_count+1;
  end
 endtask
 initial begin
  reset_all();
  // Record values are from the real four-detection reference post structure.
  // This test qualifies rendering only; it is not NPU→CPU→OSD E2E evidence.
  wr('h700,1);wr('h704,32'h21);wr('h708,1);wr('h70c,0);
  wr('h710,200);wr('h714,271);wr('h718,267);wr('h71c,444);wr('h700,2);
  repeat(12)@(negedge pclk);if(id!=0)$fatal(1,"midframe commit tore display");
  boundary();repeat(6)@(negedge nclk);if(id!='h21||generation!=1)$fatal(1,"frame ID commit");
  check_pixel(400,262,1);check_pixel(401,263,1);check_pixel(402,264,0);
  check_pixel(533,607,1);check_pixel(534,608,0);check_pixel(399,262,0);
  boundary();if(age!=1)$fatal(1,"result age");
  // Empty second result clears the old boxes atomically at a display boundary.
  wr('h700,1);wr('h704,32'h22);wr('h708,0);wr('h700,2);
  check_pixel(400,262,1);boundary();repeat(6)@(negedge nclk);
  check_pixel(400,262,0);if(id!='h22||generation!=2||error)$fatal(1,"empty result did not replace frame");
  $display("OSD_TWO_RESULT_PASS ids=33,34 generations=2 green_checks=%0d",green_count);
  // Out-of-range coordinates clip, signed negatives cannot overflow.
  wr('h700,1);wr('h704,35);wr('h708,1);wr('h70c,0);
  wr('h710,32'h80000000);wr('h714,0);wr('h718,32'h7fffffff);wr('h71c,32'h7fffffff);wr('h700,2);
  boundary();repeat(6)@(negedge nclk);
  check_pixel(0,0,1);check_pixel(1279,719,1);check_pixel(4,4,0);
  if(error)$fatal(1,"clipping falsely failed");
  $display("OSD_COORDINATE_CLIP_PASS");
  reset_all();wr('h700,1);wr('h704,9);wr('h708,1);wr('h700,2);
  if(!error)$fatal(1,"incomplete coordinates accepted");
  $display("OSD_INCOMPLETE_REJECT_PASS");
  reset_all();wr('h700,1);wr('h704,10);wr('h708,0);wr('h700,2);wr('h704,11);
  if(!error)$fatal(1,"pending bank modified");
  $display("OSD_BUSY_REJECT_PASS");
  $display("OSD_SUITE_PASS");
  completion_file=$fopen("qualification.done","w");$fdisplay(completion_file,"OSD_SUITE_PASS");$fclose(completion_file);$finish;
 end
 initial begin #200000;$fatal(1,"OSD watchdog");end
endmodule
