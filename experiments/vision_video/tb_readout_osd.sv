`timescale 1ns/1ps
module tb_readout_osd;
 reg nclk=0,pclk=0,rst_n=0;
 always #10 nclk=~nclk;
 always #6.734 pclk=~pclk;
 reg wr=0;reg[11:0]addr=0;reg[31:0]value=0;
 wire[31:0]read_data,id,age,generation;wire error;
 wire ready,boundary,raw_vs,raw_hs,raw_de,de,hs,vs;
 wire[7:0]r,g,b;wire[10:0]x,y;wire[23:0]rgb;
 reg[31:0]source=0;
 hdmi_readout readout(.pix_clk(pclk),.rst_n,.s_tready(ready),.s_tvalid(1'b1),.s_tdata(source),
  .s_tuser(1'b0),.s_tlast(1'b0),.r0_en(boundary),.vs_out(raw_vs),.hs_out(raw_hs),.de_out(raw_de),
  .r_out(r),.g_out(g),.b_out(b),.x_out(x),.y_out(y));
 vision_detection_osd osd(.nclk,.nrst_n(rst_n),.pclk,.prst_n(rst_n),
  .cfg_wr(wr),.cfg_addr(addr),.cfg_data(value),.cfg_rd_addr(12'h700),.cfg_rd_data(read_data),
  .frame_boundary(boundary),.pixel_x(x),.pixel_y(y),.de_i(raw_de),.hs_i(raw_hs),.vs_i(raw_vs),.rgb_i({r,g,b}),
  .de_o(de),.hs_o(hs),.vs_o(vs),.rgb_o(rgb),.displayed_frame_id(id),.display_age(age),
  .display_generation(generation),.protocol_error(error));
 integer sx,sy,count0=0,count1=0,green0=0,green1=0,fd;
 reg expected_de,expected_hs,expected_vs;reg[23:0]expected_rgb;
 reg hit;
 always @(negedge pclk)begin
  sx=readout.h_count-260;sy=readout.v_count-25;
  source={8'd0,8'(sx),8'(sy),8'(sx^sy)};
 end
 // Compare the actual registered readout output and the one-cycle OSD output.
 always @(posedge pclk)if(rst_n)begin
  expected_de=raw_de;expected_hs=raw_hs;expected_vs=raw_vs;
  hit=id==17&&x>=100&&x<200&&y>=20&&y<120&&(x<102||x>=198||y<22||y>=118);
  expected_rgb=raw_de?(hit?24'h20ff40:{r,g,b}):24'd0;
  if(raw_de&&id==17)begin
   if(x!=count0%1280||y!=count0/1280||{r,g,b}!=={8'(x),8'(y),8'(x^y)})$fatal(1,"readout coordinates/RGB frame0");
   count0=count0+1;if(hit)green0=green0+1;
  end
  if(raw_de&&id==18)begin
   if(x!=count1%1280||y!=count1/1280||{r,g,b}!=={8'(x),8'(y),8'(x^y)})$fatal(1,"readout coordinates/RGB frame1");
   count1=count1+1;if(hit)green1=green1+1;
  end
  #0.001;
  if(de!==expected_de||hs!==expected_hs||vs!==expected_vs||rgb!==expected_rgb||error)
   $fatal(1,"readout/OSD registered pixel or sync mismatch");
 end
 task put(input[11:0]a,input[31:0]v);
 begin @(negedge nclk);wr=1;addr=a;value=v;@(negedge nclk);wr=0;end endtask
 initial begin
  repeat(20)@(negedge nclk);rst_n=1;
  put(12'h700,1);put(12'h704,17);put(12'h708,1);put(12'h70c,0);
  put(12'h710,50);put(12'h714,150);put(12'h718,100);put(12'h71c,200);put(12'h700,2);
  wait(id==17);wait(count0==921600);@(negedge pclk);
  if(green0!=784||generation!=1)$fatal(1,"first complete actual readout overlay coverage");
  // The next complete result contains no detections and must clear every box.
  wait(!read_data[0]);put(12'h700,1);put(12'h704,18);put(12'h708,0);put(12'h700,2);
  wait(id==18);wait(count1==921600);@(negedge pclk);
  if(green1!=0||generation!=2||count0!=921600)$fatal(1,"second actual readout empty result coverage");
  $display("READOUT_OSD_PASS frames=2 pixels=1843200 first_green=784 second_green=0 aligned_RGB_DE_HS_VS=1");
  fd=$fopen("qualification.done","w");$fdisplay(fd,"READOUT_OSD_PASS");$fclose(fd);$finish;
 end
 initial begin #70000000;$fatal(1,"readout bounded timeout id=%0d count=%0d/%0d",id,count0,count1);end
endmodule
