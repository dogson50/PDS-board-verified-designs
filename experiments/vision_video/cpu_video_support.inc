// Included inside the existing independent CPU/DDR scoreboard, not in RTL.
static constexpr unsigned VIDEO_BYTES=1280*720*4;
std::vector<uint8_t> video_mem=std::vector<uint8_t>(3*VIDEO_BYTES,0xa5);
std::vector<uint8_t> video_seen=std::vector<uint8_t>(3*VIDEO_BYTES,0);
std::vector<uint8_t> input_tile,camera_original;
std::vector<uint32_t> capture_pixels;
unsigned capture_state=4,capture_index=0,capture_generation=0,capture_commits=0;
uint64_t video_aw=0,video_ar=0,video_read_bytes=0,video_write_bytes=0;
bool rvideo=false,wvideo=false;
unsigned render_index=0,render_frame=0,rendered=0,render_checked=0,render_green=0;
bool render_active=false,pixel_pending=false;uint32_t expected_pixel=0;

bool is_video(unsigned a)const {
 return (a>>24)<3&&(a&0xffffffu)<VIDEO_BYTES;
}
unsigned video_index(unsigned a)const {
 check(is_video(a),"video physical address outside three W0 banks");
 return (a>>24)*VIDEO_BYTES+(a&0xffffffu);
}
void prepare_capture(unsigned frame){
 check(frame<3&&capture_state==4,"capture source ownership");
 if(camera_original.empty())camera_original.assign(mem.begin()+0x2800000,mem.begin()+0x2800000+2764800);
 capture_pixels.resize(1280*720);
 for(unsigned p=0;p<capture_pixels.size();++p){
  unsigned r=camera_original[3*p],g=camera_original[3*p+1],b=camera_original[3*p+2];
  if(frame==1){r=(r&0xf8)|(r>>5);g=(g&0xfc)|(g>>6);b=(b&0xf8)|(b>>5);}
  if(frame==2)r=g=b=0;
  capture_pixels[p]=(r<<16)|(g<<8)|b;
 }
 input_tile.assign(6553600,0);resize.resize(640*640*3);
 for(unsigned y=0;y<640;++y)for(unsigned x=0;x<640;++x){
  unsigned word=y>=140&&y<500?capture_pixels[((y-140)*2)*1280+x*2]:0x727272;
  for(unsigned c=0;c<3;++c){
   unsigned pixel=(word>>(16-8*c))&255;
   resize[(y*640+x)*3+c]=pixel;
   input_tile[tileoff(y,x,c,640,640)]=std::min(127u,(pixel*128+127)/255);
  }
 }
 if(frame==0)check(!std::memcmp(input_tile.data(),gold.data(),input_tile.size()),"new video path independent reference input differs from original Golden");
 capture_generation=frame;capture_index=0;capture_state=0;
 std::cout<<"VIDEO_CAPTURE_QUEUED frame="<<frame<<" format="<<(frame==0?"RGB888_DIAGNOSTIC_IN_W0_WORDS":frame==1?"ACTUAL_RGB565_EXPANSION":"RGB565_ZERO")
  <<" input_crc="<<std::hex<<crc((uint8_t*)capture_pixels.data(),VIDEO_BYTES)<<std::dec<<std::endl;
}
bool box_hit(unsigned frame,unsigned x,unsigned y)const {
 const auto&r=records[frame];check(r.size()>=4,"render before actual CPU result record");
 auto clip=[](int64_t v,int lo,int hi){return int(std::max<int64_t>(lo,std::min<int64_t>(hi,v)));};
 for(unsigned i=0;i<std::min(8u,r[0]);++i){
  int x1=clip(int32_t(r[4+6*i]),0,640)*2,x2=clip(int32_t(r[6+6*i]),0,640)*2;
  int y1=clip(int64_t(int32_t(r[5+6*i]))-140,0,360)*2,y2=clip(int64_t(int32_t(r[7+6*i]))-140,0,360)*2;
  if(x1<x2&&y1<y2&&int(x)>=x1&&int(x)<x2&&int(y)>=y1&&int(y)<y2&&
    (int(x)-x1<2||x2-int(x)<=2||int(y)-y1<2||y2-int(y)<=2))return true;
 }
 return false;
}
void begin_render(unsigned frame){
 check(frame==rendered&&!render_active&&!pixel_pending,"OSD render ownership");
 check(d.osd_display_id==frame+1&&d.osd_generation==frame+1,"CPU-to-OSD committed frame identity");
 check(!d.osd_error,"OSD protocol error");
 render_frame=frame;render_index=0;render_checked=0;render_green=0;render_active=true;
}
void video_prepare(){
 d.video_start_i=0;d.video_valid_i=0;d.video_first_i=0;d.video_last_i=0;d.video_data_i=0;
 d.osd_frame_boundary_i=(ui%2083333)==0; // Functional display commit at ~60Hz.
 d.osd_de_i=render_active;d.osd_pixel_x_i=0;d.osd_pixel_y_i=0;d.osd_rgb_i=0;
 if(!d.rst_n)return;
 if(capture_state==0&&d.video_slot_ready_o)d.video_start_i=1;
 if(capture_state==2){
  d.video_valid_i=1;d.video_first_i=capture_index==0;
  d.video_last_i=capture_index+1==capture_pixels.size();d.video_data_i=capture_pixels[capture_index];
 }
 if(render_active){
  d.osd_pixel_x_i=render_index%1280;d.osd_pixel_y_i=render_index/1280;
  unsigned i=render_frame*VIDEO_BYTES+render_index*4;
  d.osd_rgb_i=video_mem[i]|(unsigned(video_mem[i+1])<<8)|(unsigned(video_mem[i+2])<<16);
 }
}
void video_sample(){
 if(capture_state==0&&d.video_start_i)capture_state=1;
 else if(capture_state==1){check(d.video_frame_enable_o,"actual frame admission");capture_state=2;}
 else if(capture_state==2){
  check(d.video_frame_enable_o,"camera frame disabled before its real tail");
  if(++capture_index==capture_pixels.size())capture_state=3;
 }
 if(d.video_commit_o){
  check(capture_state==3&&!d.video_write_error_o,"actual W0 frame commit");
  check(video_write_bytes==(capture_generation+1ull)*VIDEO_BYTES,"W0 full-frame accepted byte count");
  for(unsigned i=capture_generation*VIDEO_BYTES;i<(capture_generation+1)*VIDEO_BYTES;++i)check(video_seen[i],"W0 missing source byte");
  check(!std::memcmp(video_mem.data()+capture_generation*VIDEO_BYTES,capture_pixels.data(),VIDEO_BYTES),"actual W0 pixel bytes differ from external source");
  ++capture_commits;capture_state=4;
  std::cout<<"VIDEO_W0_DDR_COMMIT frame="<<capture_generation<<" bytes="<<VIDEO_BYTES<<" AW="<<video_aw<<" total_B="<<br<<std::endl;
 }
 if(d.video_frame_valid_o)check(d.video_paused_o&&!d.video_slot_ready_o,"leased video can be overwritten");
 check(!d.video_fault_o&&!d.video_overflow_o,"video ownership/overflow fault");
 if(pixel_pending){
  check(d.osd_de_o&&d.osd_rgb_o==expected_pixel,"actual CPU detection-to-OSD pixel mismatch");
  ++render_checked;if(expected_pixel==0x20ff40)++render_green;
  if(render_checked==1280*720){
   check(render_frame<2?render_green>0:render_green==0,"real detection overlay/empty frame coverage");
   ++rendered;
   std::cout<<"VIDEO_CPU_OSD_FRAME_PASS frame="<<render_frame<<" source_id="<<d.osd_display_id<<" detections="<<records[render_frame][0]
    <<" pixels="<<render_checked<<" green="<<render_green<<std::endl;
   if(rendered==3){
    check(frames==3&&reported==3&&completed==222&&rearm_markers==2&&irq_acks>=222&&ticks>0,"joint CPU/NPU/IRQ/rearm coverage");
    check(records[0][0]==4&&records[1][0]>0&&records[2][0]==0,"reference/RGB565/zero actual CPU result counts");
    check(records[0]!=records[2]&&records[1]!=records[2],"input did not affect actual detection records");
    check(capture_commits==3&&video_read_bytes==3ull*1843200&&video_aw==3*7200&&video_ar==3*3600,"joint source DDR transaction coverage");
    std::cout<<"VIDEO_CPU_NPU_OSD_PASS frames=3 ops=222 conv=189 original_full_golden=1 rgb565_and_zero_metamorphic_only=1 CPU_cycles="<<ui
     <<" NPU_cycles="<<npu<<" video_AR="<<video_ar<<" video_AW="<<video_aw<<" AR="<<ar<<" AW="<<aw<<" B="<<br<<" IRQ_EOI="<<irq_acks<<std::endl;done=true;
   }
  }
 }
 pixel_pending=render_active;
 if(render_active){
  expected_pixel=box_hit(render_frame,d.osd_pixel_x_i,d.osd_pixel_y_i)?0x20ff40:d.osd_rgb_i;
  if(++render_index==1280*720)render_active=false;
 }
}
