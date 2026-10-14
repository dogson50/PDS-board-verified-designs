`include "soc_address_map.vh"
`timescale 1ns/1ps
// Real RX primitives + B044 CRC/CDC/parser + admission + C09 shared DMA +
// actual RV32/cache/UART RTL + stalled AXI memory + real HDMI readout.
// The AXI memory is a functional DDR replacement, not a PHY timing model.
module tb_video_multiframe;
 parameter H=1280,V=240,WITH_SD=0,DDR_B_DELAY=200,PIPELINED_B=1,FRAMES=4,SD_REPEAT=0;
 integer wr_rd_overlap=0;
 integer sd_duplex_overlap=0;
 reg ui_clk=0,ref_clk=0,pix_clk=0,rxc=0,mclk=0,rst_n=0,display_rst_n=0;
 always #2.5 ui_clk=~ui_clk;
 always #4 ref_clk=~ref_clk;
 initial begin #0.9;forever #4 mclk=~mclk;end
 always #6.734 pix_clk=~pix_clk;
 initial begin #1.3;forever #4 rxc=~rxc;end
 GTP_GRS GRS_INST(.GRS_N(rst_n));
 reg [3:0] rxd=0;reg rxctrl=0;
 wire uart_tx,sdclk;tri1 sdcmd;tri1 [3:0] sddat;
 `include "joint_cpu_wiring.vh"
 wire [31:0] sd_commands,sd_sectors;
 defparam cpu.u_peripherals.u_axi2sd.INIT_PRECLOCKS=WITH_SD?80:64000;
 generate if(WITH_SD)begin: g_sd
   // Keep card clock ratios at 200/50 MHz; shorten only power-up idle clocks.
   sd_card_read_model card(.clk(sdclk),.rst_n(rst_n),.cmd(sdcmd),.dat(sddat),
                           .commands(sd_commands),.sectors(sd_sectors));
 end else begin
   assign sd_commands=0;assign sd_sectors=0;
 end endgenerate
 wire wu,wv,wl,fs,fd,fb,pending,slot,gate,abort_toggle,abort_done,full,commit;
 wire [31:0] wd,frames,packets,pixels,errors,fcs_bad,fcs_malformed;
 wire [2:0] ring;
 wire ru,rv,rl,ready,ren,rseq_valid;
 wire [31:0] rd,rseq;
 wire [7:0] committed_buf;
 reg [7:0] wb=0,rb=0;
 reg commit_d=0,commit_toggle=0;
 integer commits=0;
 reg [2:0] ring_s1=1,ring_s2=1;
 always @(posedge ui_clk)begin
   if(!rst_n)begin commit_d<=0;commit_toggle<=0;commits<=0;rb<=0;wb<=0;ring_s1<=1;ring_s2<=1;end
   else begin
    commit_d<=commit;
    if(commit&&!commit_d)begin
      if(committed_buf!==8'(commits%3))
        $fatal(1,"frame slot sequence mismatch commit=%0d slot=%0d",commits,committed_buf);
      commits<=commits+1;commit_toggle<=~commit_toggle;rb<=committed_buf;
    end
    ring_s1<=ring;ring_s2<=ring_s1;
    case(ring_s2)1:wb<=0;2:wb<=1;4:wb<=2;default:;endcase
   end
 end
 b044_eth_w0_adapter #(.H_ACTIVE(H),.V_ACTIVE(V)) eth(
  .pix_clk(pix_clk),.pix_rst_n(display_rst_n),.rst_n(rst_n),.ref_clk(ref_clk),
  .phy0_rxc(rxc),.phy0_rxctrl(rxctrl),.phy0_rxd(rxd),
  .phy0_txc(),.phy0_txctrl(),.phy0_txd(),.phy0_mdc(),.phy0_mdio(),
  .w0_tuser(wu),.w0_tvalid(wv),.w0_tdata(wd),.w0_tlast(wl),
  .packet0_pending(pending),.w0_frame_ready(slot),
  .r0_tuser(ru),.r0_tvalid(rv),.r0_tdata(rd),.r0_tlast(rl),.r0_tready(ready),
  .r0_frame_sequence(rseq),.r0_frame_sequence_valid(rseq_valid),
  .frame_count(frames),.packet_count(packets),.pixel_count(pixels),.error_count(errors),
  .fcs_bad_count(fcs_bad),.fcs_malformed_count(fcs_malformed),
  .frame_start(fs),.frame_done(fd),.frame_bad(fb));
 pc_w0_admission #(.PREPARSER_FENCE(1)) admission(
  .clk(ref_clk),.rst_n(rst_n),.frame_start(fs),.frame_bad(fb),.fifo_overflow(full),
  .pixel_valid(wv),.pixel_last(wl),.commit_toggle(commit_toggle),.abort_done_toggle(abort_done),
  .packet0_pending(pending),.can_start_frame(slot),.frame_enable(gate),
  .abort_toggle(abort_toggle),.write_ring(ring),.debug_word());
 reg ren_toggle=0,ren_seen=0;reg [1:0] ren_sync=0;
 always @(posedge pix_clk)if(!display_rst_n)ren_toggle<=0;else if(ren)ren_toggle<=~ren_toggle;
 always @(posedge ui_clk)if(!rst_n)begin ren_sync<=0;ren_seen<=0;end
 else begin ren_sync<={ren_sync[0],ren_toggle};ren_seen<=ren_sync[1];end
 integrated_dma_fixture #(.H(H),.V(V),.DELAY(DDR_B_DELAY),.PIPELINED_B(PIPELINED_B)) ram(
 .clk(ui_clk),.rst_n(rst_n),.inject_read_error(1'b0),.inject_write_error(1'b0),.cpu_error(1'b0),
 .vclk(ref_clk),.pclk(pix_clk),.mclk(mclk),.vu(wu&&gate),.vv(wv&&gate),.vl(wl&&gate),.vd(wd),.wb(wb),.rb(rb),
 .abort_toggle(abort_toggle),.abort_done(abort_done),.commit(commit),.full(full),.committed_buf(committed_buf),
 .ren(ren_sync[1]^ren_seen),.rready_pixel(ready),.ru(ru),.rv(rv),.rl(rl),.rd(rd),.rseq(rseq),.rseq_valid(rseq_valid),
 .c1_addr(dma_w1_addr_base_o),.c1_words(dma_w1_filesize_o),.c1_data(dma_w1_tdata_o),.c1_strb(dma_w1_tstrb_o),.c1_start(dma_w1_write_start_o),.c1_valid(dma_w1_tvalid_o),
 .c1_ready(dma_w1_tready_i),.c1_done(dma_w1_done_i),.c1_error(dma_w1_error_i),
 .c2_addr(dma_w2_addr_base_o),.c2_words(dma_w2_filesize_o),.c2_data(dma_w2_tdata_o),.c2_strb(dma_w2_tstrb_o),.c2_start(dma_w2_write_start_o),.c2_valid(dma_w2_tvalid_o),
 .c2_ready(dma_w2_tready_i),.c2_done(dma_w2_done_i),.c2_error(dma_w2_error_i),
 .cr_addr(dma_r2_addr_base_o),.cr_words(dma_r2_filesize_o),.cr_start(dma_r2_read_start_o),.cr_ready(dma_r2_tready_o),
 .cr_data(dma_r2_tdata_i),.cr_valid(dma_r2_tvalid_i),.cr_last(dma_r2_tlast_i),
 .ci_addr(dma_r3_addr_base_o),.ci_words(dma_r3_filesize_o),.ci_start(dma_r3_read_start_o),.ci_ready(dma_r3_tready_o),
 .ci_data(dma_r3_tdata_i),.ci_valid(dma_r3_tvalid_i),.ci_last(dma_r3_tlast_i),
 .nw_req_o(1'b0),.nw_addr_o(32'd0),.nw_beats_o(16'd0),.nw_data_o(256'd0),.nw_strb_o(32'd0),
 .nr_req_o(1'b0),.nr_addr_o(32'd0),.nr_beats_o(16'd0));
 wire de,vs,hs;wire [7:0] r,g,b;
 hdmi_readout #(.H_ACTIVE(H),.V_ACTIVE(V)) hdmi(
  .pix_clk(pix_clk),.rst_n(display_rst_n),.s_tready(ready),.s_tvalid(rv),.s_tdata(rd),
  .s_tuser(ru),.s_tlast(rl),.r0_en(ren),.de_out(de),.vs_out(vs),.hs_out(hs),.r_out(r),.g_out(g),.b_out(b));
 always @(posedge ref_clk)if(rst_n && wv && gate && rv && ready)wr_rd_overlap++;
 always @(posedge ui_clk)if(rst_n && WITH_SD &&
   dma_w2_tvalid_o && dma_w2_tready_i && wv && gate && rv && ready)sd_duplex_overlap++;
 function automatic [15:0] pattern(input integer id,input integer pixel);
   pattern=(pixel*73)^(pixel>>8)^(id*16'h3529);
 endfunction
 function automatic [31:0] rgb(input [15:0] p);
   rgb={8'd0,p[15:11],p[15:13],p[10:5],p[10:9],p[4:0],p[4:2]};
 endfunction
 function automatic [31:0] crc_byte(input [31:0] c,input [7:0] d);
   reg [31:0] v;begin v=c^d;for(integer i=0;i<8;i++)v=v[0]?(v>>1)^32'hedb88320:v>>1;crc_byte=v;end
 endfunction
 reg [7:0] pkt[0:2047];
 task automatic be16(input integer idx,input integer val);pkt[idx]=val>>8;pkt[idx+1]=val;endtask
 task automatic send_byte(input [7:0] v,input bit en);
   // PHY RX-ID: data arrives before each corresponding clock edge.
   @(negedge rxc);#0.2;rxd=v[3:0];rxctrl=en;
   @(posedge rxc);#0.2;rxd=v[7:4];rxctrl=en;
 endtask
 task automatic packet(input integer id,input integer pid,input bit corrupt);
   integer n,start,count,len,total,checksum;reg [15:0] p;reg [31:0] crc;
   start=pid*700;count=H*V-start;if(count>700)count=700;len=count*2;total=(H*V*2+1399)/1400;
   for(n=0;n<2048;n++)pkt[n]=0;
   for(n=0;n<7;n++)pkt[n]=8'h55;pkt[7]=8'hd5;
   for(n=8;n<14;n++)pkt[n]=8'hff;
   pkt[14]=2;pkt[19]=1;be16(20,16'h0800);pkt[22]=8'h45;be16(24,48+len);pkt[30]=64;pkt[31]=17;
   pkt[34]=169;pkt[35]=254;pkt[36]=82;pkt[37]=148;
   pkt[38]=169;pkt[39]=254;pkt[40]=82;pkt[41]=2;
   checksum=0;for(n=22;n<42;n+=2)checksum+=pkt[n]*256+pkt[n+1];
   checksum=(checksum&65535)+(checksum>>16);be16(32,(~checksum)&65535);
   be16(42,5000);be16(44,5000);be16(46,28+len);
   pkt[50]="C";pkt[51]="A";pkt[52]="M";pkt[53]="0";pkt[57]=id;
   be16(58,pid);be16(60,total);be16(62,H);be16(64,V);pkt[66]=1;be16(68,len);
   for(n=0;n<count;n++)begin p=pattern(id,start+n);be16(70+n*2,p);end
   crc=32'hffffffff;for(n=8;n<70+len;n++)crc=crc_byte(crc,pkt[n]);crc=~crc;
   if(corrupt)crc=crc^1;
   for(n=0;n<4;n++)pkt[70+len+n]=crc>>(8*n);
   for(n=0;n<74+len;n++)send_byte(pkt[n],1);
   repeat(24)send_byte(0,0);
 endtask
 integer checked=0,hdmi_checked=0,uart_bytes=0,expected_frame=1,sd_video_overlap=0;
 integer previous_frame=1,displayed_frames=0,matched_id;
 reg [FRAMES-1:0] displayed_mask=0;
 always @(posedge ref_clk)if(rst_n && WITH_SD && wv && gate && cpu.u_peripherals.u_axi2sd.dma_active_q)
   sd_video_overlap++;
 reg [31:0] expected_rgb;
 always @(posedge pix_clk)if(display_rst_n&&ready)begin
   if(!rv)$fatal(1,"HDMI underrun pixel=%0d",checked);
   // A frame committed after the read request may legitimately repeat the
   // previous display frame. Identify only at SOF, then check every pixel
   // against that same ID; tearing and out-of-order display remain fatal.
   if(checked%(H*V)==0)begin
     matched_id=0;
     for(integer id=1;id<=FRAMES;id++)
       if(rd===rgb(pattern(id,0)))matched_id=id;
     if(matched_id==0 || matched_id<previous_frame || matched_id>commits)
       $fatal(1,"invalid display frame id=%0d previous=%0d commits=%0d",matched_id,previous_frame,commits);
     expected_frame=matched_id;previous_frame=matched_id;
   end
   expected_rgb=rgb(pattern(expected_frame,checked%(H*V)));
   if(rd!==expected_rgb)$fatal(1,"R0 pixel mismatch index=%0d got=%h expected=%h",checked,rd,expected_rgb);
   if(ru!==((checked%(H*V))==0)||rl!==(checked%H==H-1))$fatal(1,"R0 frame/line marker mismatch");
   checked++;
   #0.1;
   if(!de||{r,g,b}!==expected_rgb[23:0])$fatal(1,"HDMI RGB mismatch");
   hdmi_checked++;
   if(hdmi_checked%(H*V)==0)begin
     displayed_mask[expected_frame-1]=1'b1;displayed_frames++;
     $display("DISPLAY_FRAME id=%0d commits=%0d checked=%0d",expected_frame,commits,hdmi_checked);
   end
 end
 // Decode the physical UART pin produced by CPU MMIO writes.
 initial forever begin
   reg [7:0] value;
   @(negedge uart_tx);if(rst_n)begin
    #(1085.069*1.5);for(integer i=0;i<8;i++)begin value[i]=uart_tx;#1085.069;end
    if(value!=8'd74)$fatal(1,"CPU memory selfcheck or UART failed byte=%h",value);
    if(!uart_tx)$fatal(1,"UART stop bit");uart_bytes++;
   end
 end
 initial begin
   repeat(100)@(negedge ui_clk);rst_n=1;
   repeat(100)@(negedge ref_clk);
   // Align video traffic with native card initialization finishing. This
   // observes commands on pins; initialization itself runs at real ratios.
   if(WITH_SD)wait(sd_commands>=7);
   // FCS error must never become a W0 frame.
   packet(9,0,1);repeat(5000)@(negedge ref_clk);
   if(frames||pixels||commits)$fatal(1,"bad FCS reached W0");
   // Incomplete frame followed by packet0 exercises real drain/reset ACK.
   packet(7,0,0);repeat(3000)@(negedge ref_clk);
   for(integer p=0;p<(H*V*2+1399)/1400;p++)packet(1,p,0);
   wait(commits==1);repeat(50)@(negedge pix_clk);display_rst_n=1;
   fork
     begin
       wait(checked>0);
       for(integer id=2;id<=FRAMES;id++)begin
         for(integer p=0;p<(H*V*2+1399)/1400;p++)packet(id,p,0);
         wait(commits==id);
         // Ensure every generated frame is displayed before moving on;
         // frame slots still wrap and each next write overlaps an R0 read.
         wait(displayed_mask[id-1]);
       end
     end
     begin wait(&displayed_mask);end
   join
   if(wr_rd_overlap==0)$fatal(1,"no W0/R0 pixel overlap");
   $display("VIDEO_DUPLEX_PASS frames=%0d displayed_frames=%0d simultaneous_W0_R0_samples=%0d",FRAMES,displayed_frames,wr_rd_overlap);
   if(WITH_SD)begin
     // The internal DDR-done latch clears as the two sides complete.
     // Observe the software-visible sticky completion, including error status.
     wait(sd_sectors>=1 && cpu.u_peripherals.u_axi2sd.done_sticky && !cpu.u_peripherals.u_axi2sd.dma_active_q);
     if(cpu.u_peripherals.u_axi2sd.error_sticky || cpu.u_peripherals.u_axi2sd.dma_active_q)
       $fatal(1,"SD DMA completion has error or remains active");
     if(H*V>=640*480 && sd_video_overlap==0)$fatal(1,"SD and video did not overlap");
     for(integer i=0;i<512;i++)
       if(ram.mem[13631488+32'hf0000+i]!==8'((i*37)^4^8'h5a))
         $fatal(1,"SD DDR byte mismatch offset=%0d got=%h",i,ram.mem[13631488+32'hf0000+i]);
     $display("NATIVE_SD_DDR_PASS bytes=512 commands=%0d card_sectors=%0d CPU_MMIO=1 video_overlap_pixels=%0d",sd_commands,sd_sectors,sd_video_overlap);
     if(SD_REPEAT)begin
       if(sd_sectors<2 || sd_duplex_overlap==0)$fatal(1,"missing repeated SD/W0/R0 concurrency sectors=%0d overlap=%0d",sd_sectors,sd_duplex_overlap);
       $display("SD_VIDEO_DUPLEX_PASS sectors=%0d W2_handshake_with_W0_R0_samples=%0d",sd_sectors,sd_duplex_overlap);
     end
   end
   if(uart_bytes<5||ram.aw_count<20||ram.ar_count<20||commits!=FRAMES||frames!=FRAMES||full)
     $fatal(1,"insufficient concurrent coverage UART=%0d W/R=%0d/%0d frames=%0d",uart_bytes,ram.aw_count,ram.ar_count,frames);
   if(abort_toggle!==abort_done)$fatal(1,"missing abort ACK");
   $display("VIDEO_MULTIFRAME_PASS geometry=%0dx%0d pixels=%0d HDMI=%0d CPU_UART=%0d DDR_AW=%0d DDR_AR=%0d commit=%0d abort_ACK=1 bad_FCS_discard=1 max_arb_wait=%0d pending_B_highwater=%0d",H,V,checked,hdmi_checked,uart_bytes,ram.aw_count,ram.ar_count,commits,ram.max_wait,ram.max_pending_B);
   $finish;
 end
 initial begin #200000000;
   $display("SD timeout diagnostic commands=%0d sectors=%0d cardstat=%0d HS=%h active=%b done=%b error=%b dest=%h",sd_commands,sd_sectors,cpu.u_peripherals.u_axi2sd.card_stat,cpu.u_peripherals.u_axi2sd.hs_status,cpu.u_peripherals.u_axi2sd.dma_active_q,cpu.u_peripherals.u_axi2sd.done_sticky,cpu.u_peripherals.u_axi2sd.error_sticky,cpu.u_peripherals.u_axi2sd.dma_dest_q);
   $fatal(1,"joint timeout frames=%0d pixels=%0d commits=%0d checked=%0d errors=%0d parser=%0d FCS=%0d/%0d",frames,pixels,commits,checked,errors,eth.u_b044_link.pc_raw_byte_count,fcs_bad,fcs_malformed);
 end
 always @(posedge ui_clk)if(rst_n && WITH_SD && cpu.u_peripherals.u_axi2sd.error_sticky)
   $fatal(1,"SD error commands=%0d sectors=%0d cardstat=%0d HS=%h",sd_commands,sd_sectors,cpu.u_peripherals.u_axi2sd.card_stat,cpu.u_peripherals.u_axi2sd.hs_status);
endmodule
