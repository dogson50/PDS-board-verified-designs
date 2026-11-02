`timescale 1ns/1ps
module tb_hdmi_osd_diagnostic;
 reg clk=0,nclk=0,pclk=0,rst_n=0;
 always #4 clk=~clk;
 always #10 nclk=~nclk;
 always #6.734 pclk=~pclk;
 reg wv=0,rv=0;reg[11:0]wa=0,ra=0;reg[31:0]wd=0;
 wire wr,rr,wb,rb,nwe,nre;wire[11:0]nwa,nra;wire[31:0]nwd,rd,osd_rd;
 npu_mmio_cdc cdc(.clk,.rst_n,.npu_clk(nclk),.npu_rst_n(rst_n),
  .wr_valid_i(wv),.wr_ready_o(wr),.wr_addr_i(wa),.wr_data_i(wd),.wr_rsp_valid_o(wb),.wr_rsp_ready_i(1'b1),
  .rd_valid_i(rv),.rd_ready_o(rr),.rd_addr_i(ra),.rd_rsp_valid_o(rb),.rd_rsp_ready_i(1'b1),.rd_data_o(rd),
  .n_wr_en_o(nwe),.n_wr_addr_o(nwa),.n_wr_data_o(nwd),.n_rd_en_o(nre),.n_rd_addr_o(nra),.n_rd_data_i(osd_rd));
 wire request,raw_de,raw_hs,raw_vs;wire[23:0]raw_rgb,rgb;wire[10:0]x,y;
 wire de,hs,vs,protocol_error;wire[31:0]fid,age,generation;
 hdmi_readout raster(.pix_clk(pclk),.rst_n,.s_tready(),.s_tvalid(1'b0),.s_tdata(32'd0),
  .s_tuser(1'b0),.s_tlast(1'b0),.r0_en(request),.vs_out(raw_vs),.hs_out(raw_hs),
  .de_out(raw_de),.r_out(raw_rgb[23:16]),.g_out(raw_rgb[15:8]),.b_out(raw_rgb[7:0]),.x_out(x),.y_out(y));
 vision_detection_osd osd(.nclk,.nrst_n(rst_n),.pclk,.prst_n(rst_n),
  .cfg_wr(nwe&&nwa[11:8]==7),.cfg_addr(nwa),.cfg_data(nwd),.cfg_rd_addr(nra),.cfg_rd_data(osd_rd),
  .frame_boundary(request),.pixel_x(x),.pixel_y(y),.de_i(raw_de),.hs_i(raw_hs),.vs_i(raw_vs),.rgb_i(raw_rgb),
  .de_o(de),.hs_o(hs),.vs_o(vs),.rgb_o(rgb),.displayed_frame_id(fid),.display_age(age),.display_generation(generation),.protocol_error);
 task write_reg(input[11:0]addr,input[31:0]data);
  @(negedge clk);wv=1;wa=addr;wd=data;
  do @(posedge clk);while(!wr);
  @(negedge clk);wv=0;
  do @(posedge clk);while(!wb);
 endtask
 task read_reg(input[11:0]addr,output[31:0]data);
  @(negedge clk);rv=1;ra=addr;
  do @(posedge clk);while(!rr);
  @(negedge clk);rv=0;
  do @(posedge clk);while(!rb);
  data=rd;
 endtask
 reg[31:0]value;integer writes=0,reads=0;
 always@(posedge nclk)if(rst_n)begin if(nwe)writes++;if(nre)reads++;end
 initial begin
  repeat(30)@(negedge clk);rst_n=1;
  write_reg('h700,1);write_reg('h704,32'h48444d31);write_reg('h708,8);
  for(integer i=0;i<8;i++)begin
   write_reg('h70c,i);write_reg('h710,40+i);write_reg('h714,180+i);
   write_reg('h718,600-i);write_reg('h71c,460-i);
  end
  write_reg('h700,2);
  do read_reg('h728,value);while(value!=32'h48444d31);
  read_reg('h72c,value);if(value!=1)$fatal(1,"Generation ACK missing");
  read_reg('h700,value);if(value!=0)$fatal(1,"OSD status error %h",value);
 end
 integer pixels=0,green=0;reg[23:0]expected;reg before_de,before_hs,before_vs;
 always@(posedge pclk)if(rst_n)begin
  before_de=raw_de;before_hs=raw_hs;before_vs=raw_vs;
  expected=24'd0;
  if(generation==1&&raw_de&&x>=80&&x<1200&&y>=80&&y<640&&
     (x<96||x>=1184||y<96||y>=624))expected=24'h20ff40;
  if(generation==1&&raw_de)begin pixels++;if(expected!=0)green++;end
  #1;
  if({de,hs,vs}!=={before_de,before_hs,before_vs})$fatal(1,"Timing alignment changed");
  if(rgb!==expected)$fatal(1,"Pixel mismatch x=%0d y=%0d got=%h expected=%h",x,y,rgb,expected);
  if(protocol_error)$fatal(1,"OSD protocol error");
  if(pixels==921600)begin
   if(green!=52736||writes!=44||reads<3||fid!=32'h48444d31)$fatal(1,"Coverage incomplete");
   $display("HDMI_OSD_DIAGNOSTIC_PASS active_pixels=%0d green=%0d writes=%0d reads=%0d",pixels,green,writes,reads);
   begin integer fd;fd=$fopen("qualification.done","w");$fwrite(fd,"HDMI_OSD_DIAGNOSTIC_PASS\n");$fclose(fd);end
   $finish(0);
  end
 end
 initial begin #40000000;$fatal(1,"OSD diagnostic timeout");end
endmodule
