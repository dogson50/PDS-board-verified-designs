`timescale 1ns/1ps
module tb_npu_target_osd;
 reg nclk=0,pclk=0,nrst_n=0,prst_n=0;
 always #10 nclk=~nclk;always #7 pclk=~pclk;
 reg cfg_wr=0;reg [11:0]cfg_addr=0,cfg_rd_addr=0;reg [31:0]cfg_data=0;
 wire [31:0] cfg_rd_data,id,age,generation;
 reg boundary=0;reg [10:0]x=0,y=0;reg de=0;
 wire de_o,hs_o,vs_o,error;wire [23:0]rgb_o;
 integer count,fd,rc,address,data,pixel,k,green=0;
 reg [31:0] boxes[0:31];reg hit;
 vision_detection_osd dut(.nclk,.nrst_n,.pclk,.prst_n,.cfg_wr,.cfg_addr,.cfg_data,.cfg_rd_addr,.cfg_rd_data,
  .frame_boundary(boundary),.pixel_x(x),.pixel_y(y),.de_i(de),.hs_i(1'b0),.vs_i(1'b0),.rgb_i(24'h123456),
  .de_o,.hs_o,.vs_o,.rgb_o,.displayed_frame_id(id),.display_age(age),.display_generation(generation),.protocol_error(error));
 initial begin
  if(!$value$plusargs("count=%d",count)||count<1||count>8)$fatal(1,"count");
  $readmemh("mapped_boxes.hex",boxes,0,count*4-1);
  repeat(5)@(negedge nclk);nrst_n=1;prst_n=1;repeat(5)@(negedge nclk);
  fd=$fopen("osd_writes.txt","r");if(!fd)$fatal(1,"missing CPU helper trace");
  while(!$feof(fd))begin
   rc=$fscanf(fd,"%h %h\n",address,data);
   if(rc==2)begin
    @(negedge nclk);cfg_wr=1;cfg_addr=12'(address);cfg_data=32'(data);
    @(negedge nclk);cfg_wr=0;
   end else if(!$feof(fd))$fatal(1,"bad helper trace");
  end
  $fclose(fd);repeat(10)@(negedge pclk);
  if(id!=0||generation!=0||error)$fatal(1,"midframe or protocol violation");
  boundary=1;@(negedge pclk);boundary=0;repeat(8)@(negedge nclk);
  cfg_rd_addr='h728;#1;if(cfg_rd_data!=1)$fatal(1,"frame ACK");
  cfg_rd_addr='h72c;#1;if(cfg_rd_data!=1)$fatal(1,"generation ACK");
  cfg_rd_addr='h700;#1;if(cfg_rd_data!=0)$fatal(1,"stage did not drain");
  if(id!=1||generation!=1||error)$fatal(1,"commit failed");
  for(pixel=0;pixel<921600;pixel=pixel+1)begin
   @(negedge pclk);x=11'(pixel%1280);y=11'(pixel/1280);de=1;hit=0;
   for(k=0;k<count;k=k+1)begin
    if(x>=boxes[k*4]&&x<boxes[k*4+2]&&y>=boxes[k*4+1]&&y<boxes[k*4+3]&&
       (x-boxes[k*4]<2||boxes[k*4+2]-x<=2||y-boxes[k*4+1]<2||boxes[k*4+3]-y<=2))hit=1;
   end
   @(negedge pclk);
   if(!de_o||rgb_o!==(hit?24'h20ff40:24'h123456))$fatal(1,"pixel mismatch %0d",pixel);
   if(hit)green=green+1;
  end
  if(green==0||error)$fatal(1,"empty overlay");
  $display("TARGET_OSD_FULL720P_PASS pixels=921600 boxes=%0d green=%0d id=%0d generation=%0d",count,green,id,generation);
  $finish;
 end
 initial begin #100000000;$fatal(1,"OSD watchdog");end
endmodule
