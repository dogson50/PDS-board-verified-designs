uint64_t pixel_toggle_ps=6734;
bool pixel_level=false;
uint64_t display_ar=0,display_read_bytes=0;
bool rscanout=false;
unsigned scanout_rasters=0;

void pixel_sample(){
 if(!d.rst_n)return;
 if(pixel_pending){
  check(d.osd_de_o&&d.osd_rgb_o==expected_pixel,"actual CPU post to real DDR HDMI OSD mismatch");
  ++render_checked;if(expected_pixel==0x20ff40)++render_green;
  if(render_checked==1280*720){
   check(render_frame<2?render_green>0:render_green==0,"HDMI real detections/empty result coverage");
   ++rendered;++scanout_rasters;render_active=false;
   std::cout<<"VIDEO_CPU_HDMI_FRAME_PASS frame="<<render_frame<<" source_id="<<d.osd_display_id
    <<" detections="<<records[render_frame][0]<<" pixels="<<render_checked<<" green="<<render_green
    <<" R0_AR="<<display_ar<<" R0_bytes="<<display_read_bytes<<std::endl;
   if(rendered==3){
    check(frames==3&&reported==3&&completed==222&&rearm_markers==2&&irq_acks>=222&&ticks>0,"joint CPU/Graph74/IRQ/rearm coverage");
    check(records[0][0]==4&&records[1][0]>0&&records[2][0]==0,"reference/RGB565/zero actual CPU results");
    check(capture_commits==3&&video_read_bytes==3ull*1843200&&video_aw==3*7200&&video_ar==3*3600,"NPU video bytes/commands retained");
    check(display_ar>=3*7200&&display_read_bytes>=3ull*VIDEO_BYTES,"actual R0 DDR coverage");
    std::cout<<"VIDEO_CPU_HDMI_NPU_PASS frames=3 ops=222 conv=189 original_full_golden=1 rgb565_and_zero_metamorphic_only=1 CPU_cycles="<<ui
     <<" NPU_cycles="<<npu<<" video_AR="<<video_ar<<" video_AW="<<video_aw<<" R0_AR="<<display_ar
     <<" R0_bytes="<<display_read_bytes<<" AR="<<ar<<" AW="<<aw<<" B="<<br<<" IRQ_EOI="<<irq_acks<<std::endl;
    done=true;
   }
  }
 }
 pixel_pending=false;
 if(!render_active&&render_armed&&d.hdmi_raw_de_o&&d.hdmi_x_o==0&&d.hdmi_y_o==0){
  check(d.osd_display_id==render_frame+1,"HDMI atomic result changed before raster");
  render_active=true;render_armed=false;
 }
 if(render_active&&d.hdmi_raw_de_o){
  check(d.hdmi_x_o==render_index%1280&&d.hdmi_y_o==render_index/1280,"actual HDMI raster coordinate/order");
  check(d.hdmi_source_valid_o&&!d.hdmi_underrun_o,"actual R0 FIFO underrun/descriptor missing");
  unsigned sequence=d.hdmi_source_id_o;
  check(sequence>0&&sequence<=capture_commits,"HDMI read uncommitted video source");
  unsigned vi=(sequence-1)*VIDEO_BYTES+render_index*4;
  check(vi+4<=video_mem.size(),"HDMI committed video bank range");
  unsigned background=video_mem[vi]|(unsigned(video_mem[vi+1])<<8)|(unsigned(video_mem[vi+2])<<16);
  check(d.hdmi_raw_rgb_o==background,"actual R0 DDR pixel byte order/source/frame boundary");
  expected_pixel=box_hit(render_frame,d.hdmi_x_o,d.hdmi_y_o)?0x20ff40:background;
  pixel_pending=true;++render_index;
 }
}

void advance_pixel_before(unsigned next_ns){
 // The NPU/CPU scheduler uses 2ns grid points. Insert exact 6734ps pixel
 // half-period edges in chronological order between those grid points.
 while(pixel_toggle_ps<next_ns*1000ull){
  d.pix_clk=0;d.eval();
  if(!pixel_level)pixel_sample();
  pixel_level=!pixel_level;d.pix_clk=pixel_level;d.eval();pixel_toggle_ps+=6734;
 }
}
