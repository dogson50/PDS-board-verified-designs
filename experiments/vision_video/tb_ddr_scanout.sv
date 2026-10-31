`timescale 1ns/1ps
module tb_ddr_scanout;
 reg uclk=0,wclk=0,pclk=0,nclk=0,rst_n=0,display_on=0;
 always #2.5 uclk=~uclk;
 always #4 wclk=~wclk;
 always #6.734 pclk=~pclk;
 always #10 nclk=~nclk;
 reg wvalid=0,wfirst=0,wlast=0;reg[31:0]wdata=0;reg[7:0]bank=0;
 wire wdone,werror,overflow,ready,valid,first,last,request,seq_valid;
 wire[31:0]data,sequence_id;
 wire raw_de,raw_hs,raw_vs,de,hs,vs;wire[7:0]r,g,b;wire[10:0]x,y;wire[23:0]rgb;
 reg wr=0;reg[11:0]addr=0;reg[31:0]cfg=0;wire[31:0]status,id,age,generation;wire error;
 reg[31:0]video[0:921599],records[0:23];string dir;
 integer completed=0,displayed=0,pixels=0,frame_pixels=0,first_pixels=0,last_pixels=0,green=0,fd;
 reg first_done=0,second_done=0;
 reg[23:0]expected_rgb;reg expected_de,expected_hs,expected_vs,hit;
 integer bx1,bx2,by1,by2;
 video_dma_fixture memory(.clk(uclk),.rst_n,.pclk(wclk),
  .w0valid(wvalid),.w0first(wfirst),.w0last(wlast),.w0data(wdata),.w0bank(bank),
  .w0done(wdone),.w0error(werror),.w0overflow(overflow),
  .pixclk(pclk),.read_request(request),.read_ready(ready),.read_valid(valid),.read_first(first),.read_last(last),
  .read_data(data),.read_sequence(sequence_id),.read_sequence_valid(seq_valid),
  .inject_read_error(1'b0),.inject_write_error(1'b0),.cpu_error(1'b0),
  .c1_addr(32'd0),.c1_words(32'd0),.c1_start(1'b0),.c1_valid(1'b0),.c1_data(32'd0),.c1_strb(4'd0),
  .c2_addr(32'd0),.c2_words(32'd0),.c2_start(1'b0),.c2_valid(1'b0),.c2_data(32'd0),.c2_strb(4'd0),
  .cr_addr(32'd0),.cr_words(32'd0),.cr_start(1'b0),.cr_ready(1'b0),
  .nw_req_o(1'b0),.nw_addr_o(32'd0),.nw_beats_o(16'd0),.nw_data_o(256'd0),.nw_strb_o(32'd0),
  .nr_req_o(1'b0),.nr_addr_o(32'd0),.nr_beats_o(16'd0));
 hdmi_readout readout(.pix_clk(pclk),.rst_n(rst_n&&display_on),.s_tready(ready),.s_tvalid(valid),
  .s_tdata(data),.s_tuser(first),.s_tlast(last),.r0_en(request),.vs_out(raw_vs),.hs_out(raw_hs),
  .de_out(raw_de),.r_out(r),.g_out(g),.b_out(b),.x_out(x),.y_out(y));
 vision_detection_osd osd(.nclk,.nrst_n(rst_n),.pclk,.prst_n(rst_n&&display_on),
  .cfg_wr(wr),.cfg_addr(addr),.cfg_data(cfg),.cfg_rd_addr(12'h700),.cfg_rd_data(status),
  .frame_boundary(request),.pixel_x(x),.pixel_y(y),.de_i(raw_de),.hs_i(raw_hs),.vs_i(raw_vs),.rgb_i({r,g,b}),
  .de_o(de),.hs_o(hs),.vs_o(vs),.rgb_o(rgb),.displayed_frame_id(id),.display_age(age),
  .display_generation(generation),.protocol_error(error));
 always @(posedge uclk)if(rst_n)begin
  if(wdone)begin
   if(werror||memory.aw_count!=memory.b_count)$fatal(1,"scanout W0 early/failed commit");
   completed=completed+1;
  end
  if(overflow)$fatal(1,"scanout W0 overflow");
 end
 always @(posedge pclk)if(rst_n&&display_on)begin
  if(ready&&id!=0)begin
   if(!valid||!seq_valid)$fatal(1,"real R0 underrun or missing descriptor");
   // Production R0 TLAST marks each line; TUSER marks the frame start.
   if(first!=(frame_pixels==0)||last!=(frame_pixels%1280==1279))
    $fatal(1,"R0 frame TUSER/line TLAST pixel=%0d first=%0d last=%0d",frame_pixels,first,last);
   if(sequence_id!=id)$fatal(1,"atomic R0 commit/OSD source id alignment");
   frame_pixels=frame_pixels+1;
   if(first)first_pixels=first_pixels+1;
   if(last)last_pixels=last_pixels+1;
   if(frame_pixels==921600)frame_pixels=0;
  end
  expected_de=raw_de;expected_hs=raw_hs;expected_vs=raw_vs;
  expected_rgb=0;hit=0;
  if(raw_de&&id!=0)begin
   if(x!=pixels%1280||y!=pixels/1280)$fatal(1,"DDR raster coordinates");
   if({r,g,b}!==(id==1?video[pixels][23:0]:24'd0))$fatal(1,"R0 DDR pixel/order mismatch id=%0d pixel=%0d",id,pixels);
   for(integer k=0;k<4;k=k+1)begin
    bx1=records[k*6]*2;by1=(records[k*6+1]-140)*2;
    bx2=records[k*6+2]*2;by2=(records[k*6+3]-140)*2;
    if(id==1&&x>=bx1&&x<bx2&&y>=by1&&y<by2&&
       (x-bx1<2||bx2-x<=2||y-by1<2||by2-y<=2))hit=1;
   end
   expected_rgb=hit?24'h20ff40:{r,g,b};pixels=pixels+1;if(hit)green=green+1;
   if(pixels==921600)begin
    if(id==1)first_done=1;else if(id==2)second_done=1;else $fatal(1,"unexpected display id");
    $display("DDR_SCANOUT_FRAME_PASS source_id=%0d pixels=%0d green=%0d AR=%0d AW=%0d B=%0d",id,pixels,green,memory.ar_count,memory.aw_count,memory.b_count);
    displayed=displayed+1;pixels=0;green=0;
   end
  end else expected_rgb=raw_de?{r,g,b}:24'd0;
  #0.001;
  if(de!==expected_de||hs!==expected_hs||vs!==expected_vs||rgb!==expected_rgb||error)$fatal(1,"scanout OSD/sync mismatch");
 end
 task put(input[11:0]a,input[31:0]value);
 begin @(negedge nclk);wr=1;addr=a;cfg=value;@(negedge nclk);wr=0;end endtask
 task boxes(input integer result_id);
 begin
  wait(!status[0]);put(12'h700,1);put(12'h704,result_id);put(12'h708,result_id==1?4:0);
  if(result_id==1)for(integer k=0;k<4;k=k+1)begin
   put(12'h70c,k);put(12'h710,records[k*6]);put(12'h714,records[k*6+1]);
   put(12'h718,records[k*6+2]);put(12'h71c,records[k*6+3]);
  end
  put(12'h700,2);
 end endtask
 task capture(input integer f);
 begin
  bank=8'(f);
  for(integer i=0;i<921600;i=i+1)begin
   @(negedge wclk);wvalid=1;wfirst=i==0;wlast=i==921599;wdata=f==0?video[i]:0;
  end
  @(negedge wclk);wvalid=0;wfirst=0;wlast=0;
  wait(completed==f+1);
 end endtask
 initial begin
  if(!$value$plusargs("DATA=%s",dir))$fatal(1,"DATA required");
  $readmemh({dir,"/video0.hex"},video);$readmemh("rgb565_cpu_records.hex",records);
  repeat(20)@(negedge uclk);rst_n=1;repeat(20)@(negedge wclk);
  capture(0);boxes(1);@(negedge pclk);display_on=1;
  wait(first_done);capture(1);boxes(2);wait(second_done);@(negedge pclk);
  if(memory.aw_count!=14400||memory.b_count!=14400||memory.ar_count<14400||
     generation!=2||last_pixels!=first_pixels*720||first_pixels<2||frame_pixels!=0)$fatal(1,"scanout coverage incomplete");
  $display("DDR_SCANOUT_PASS distinct_frames=2 actual_W0_R0_AXI_HDMI=1 captured_CPU_result_stimulus=1 empty_clears_boxes=1 complete_rasters=%0d",displayed);
  fd=$fopen("qualification.done","w");$fdisplay(fd,"DDR_SCANOUT_PASS");$fclose(fd);$finish;
 end
 initial begin #120000000;$fatal(1,"scanout bounded watchdog committed=%0d id=%0d pixels=%0d AW=%0d AR=%0d",completed,id,pixels,memory.aw_count,memory.ar_count);end
endmodule
