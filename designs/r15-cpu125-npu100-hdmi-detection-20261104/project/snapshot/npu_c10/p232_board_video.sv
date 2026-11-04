`timescale 1ns/1ps
// A four-phase mailbox pins one completed DDR frame until the camera drains.
// The other two banks remain available to the HDMI writer and display.
module p232_video_lease(
 input wire ui_clk,ui_rst_n,npu_clk,npu_rst_n,
 input wire frame_done_i,frame_error_i,input wire[7:0]frame_bank_i,
 input wire acquire_i,
 output reg[7:0]write_bank_o,output reg[7:0]display_bank_o,
 output wire valid_o,output wire[31:0]base_o,
 output reg[31:0]frames_o,output reg error_o
);
 reg have_frame,grant;reg[1:0]pinned_bank;
 reg request,active;
 (* PAP_ASYNC_REG=1,syn_preserve=1 *)reg req_meta,req_sync,grant_meta,grant_sync;
 reg[1:0]selected_bank;
 wire new_grant=req_sync&&!grant&&have_frame;
 wire pin_live=grant||new_grant;
 wire[1:0]pin_bank=grant?pinned_bank:display_bank_o[1:0];
 wire[1:0]next_bank=frame_bank_i==2?2'd0:frame_bank_i[1:0]+2'd1;
 wire[1:0]next_free=pin_live&&next_bank==pin_bank?
                     (next_bank==2?2'd0:next_bank+2'd1):next_bank;
 always@(posedge ui_clk or negedge ui_rst_n)begin
  if(!ui_rst_n)begin
   req_meta<=0;req_sync<=0;have_frame<=0;grant<=0;pinned_bank<=0;
   write_bank_o<=0;display_bank_o<=0;frames_o<=0;error_o<=0;
  end else begin
   req_meta<=request;req_sync<=req_meta;
   if(frame_done_i)begin
    if(frame_error_i||frame_bank_i>2)begin error_o<=1;have_frame<=0;end
    else begin have_frame<=1;display_bank_o<=frame_bank_i;frames_o<=frames_o+1;end
    write_bank_o<={6'd0,next_free};
   end
   if(new_grant)begin grant<=1;pinned_bank<=display_bank_o[1:0];end
   if(grant&&!req_sync)grant<=0;
  end
 end
 always@(posedge npu_clk or negedge npu_rst_n)begin
  if(!npu_rst_n)begin
   grant_meta<=0;grant_sync<=0;request<=0;active<=0;selected_bank<=0;
  end else begin
   grant_meta<=grant;grant_sync<=grant_meta;
   if(!acquire_i)begin request<=0;active<=0;end
   else if(!request&&!grant_sync)request<=1;
   else if(request&&grant_sync&&!active)begin selected_bank<=pinned_bank;active<=1;end
  end
 end
 // DMA video banks are separated by 2**24 bytes (W0_DSIZEBITS), not frame size.
 assign base_o={6'd0,selected_bank,24'd0};
 assign valid_o=active&&acquire_i;
`ifndef SYNTHESIS
 always@(posedge ui_clk)if(ui_rst_n)begin
  if(frame_done_i&&grant&&frame_bank_i[1:0]==pinned_bank)
   $fatal(1,"P232_VIDEO_PIN_OVERWRITTEN");
  if(new_grant&&display_bank_o==write_bank_o)
   $fatal(1,"P232_PIN_ACTIVE_WRITER");
 end
`endif
endmodule

// Reserve page 0x7xx inside the existing NPU MMIO window for board controls.
// Requests and responses retain their owner under arbitrary backpressure.
module p232_board_mmio(
 input wire clk,rst_n,
 input wire wr_valid_i,output wire wr_ready_o,input wire[11:0]wr_addr_i,
 input wire[31:0]wr_data_i,output wire wr_rsp_valid_o,input wire wr_rsp_ready_i,
 input wire rd_valid_i,output wire rd_ready_o,input wire[11:0]rd_addr_i,
 output wire rd_rsp_valid_o,input wire rd_rsp_ready_i,output wire[31:0]rd_data_o,
 output wire ep_wr_valid,input wire ep_wr_ready,input wire ep_wr_rsp_valid,
 output wire ep_wr_rsp_ready,
 output wire ep_rd_valid,input wire ep_rd_ready,input wire ep_rd_rsp_valid,
 output wire ep_rd_rsp_ready,input wire[31:0]ep_rd_data,
 output wire cfg_valid,input wire cfg_ready,output wire[7:0]cfg_addr,
 output wire[31:0]cfg_data,input wire[31:0]cfg_rdata,input wire cfg_error,
 input wire[31:0]video_frames,input wire video_error
);
 reg wb,rb,wl,rl;
 reg write_pending,write_done,read_pending,read_done;
 reg[7:0]write_addr,read_addr;
 reg[31:0]write_data,read_data;
 wire wlocal=wr_addr_i[11:8]==7,rlocal=rd_addr_i[11:8]==7;
 wire wcfg=wr_addr_i[7:5]==0;
 wire take_write=wr_valid_i&&wr_ready_o;
 wire take_read=rd_valid_i&&rd_ready_o;
 wire take_local_write=take_write&&wlocal&&wcfg;
 assign wr_ready_o=rst_n&&!wb&&(wlocal||ep_wr_ready);
 assign rd_ready_o=rst_n&&!rb&&(rlocal||ep_rd_ready);
 assign ep_wr_valid=wr_valid_i&&rst_n&&!wb&&!wlocal;
 assign ep_rd_valid=rd_valid_i&&rst_n&&!rb&&!rlocal;
 assign ep_wr_rsp_ready=wr_rsp_ready_i&&wb&&!wl;
 assign ep_rd_rsp_ready=rd_rsp_ready_i&&rb&&!rl;
 assign wr_rsp_valid_o=wb&&(wl?write_done:ep_wr_rsp_valid);
 assign rd_rsp_valid_o=rb&&(rl?read_done:ep_rd_rsp_valid);
 assign rd_data_o=rl?read_data:ep_rd_data;
 // The config request remains owned by these registers through FIFO stalls.
 assign cfg_valid=rst_n&&write_pending;
 assign cfg_addr=write_pending?write_addr:read_addr;
 assign cfg_data=write_data;
 always@(posedge clk or negedge rst_n)begin
  if(!rst_n)begin
   wb<=0;rb<=0;wl<=0;rl<=0;
   write_pending<=0;write_done<=0;read_pending<=0;read_done<=0;
   write_addr<=0;read_addr<=0;write_data<=0;read_data<=0;
  end else begin
   if(wr_rsp_valid_o&&wr_rsp_ready_i)wb<=0;
   if(rd_rsp_valid_o&&rd_rsp_ready_i)rb<=0;
   if(take_write)begin
    wb<=1;wl<=wlocal;
    write_done<=wlocal&&!wcfg;
    if(wlocal&&wcfg)begin
     write_pending<=1;write_addr<=wr_addr_i[7:0];write_data<=wr_data_i;
    end
   end
   if(cfg_valid&&cfg_ready)begin write_pending<=0;write_done<=1;end
   if(take_read)begin
    rb<=1;rl<=rlocal;read_done<=0;
    if(rlocal)begin read_pending<=1;read_addr<=rd_addr_i[7:0];end
   end
   // A write has priority on the shared config address; reads wait for it.
   if(read_pending&&!write_pending&&!take_local_write)begin
    read_pending<=0;read_done<=1;
    case(read_addr)
     8'h20:read_data<=32'h52353635;
     8'h24:read_data<=video_frames;
     8'h28:read_data<={30'd0,video_error,cfg_error};
     default:read_data<=cfg_rdata;
    endcase
   end
  end
 end
endmodule

// Eight RGB565 pixels per read word; four RGB888 pairs per output buffer.
module p232_rgb565_pairs(
 input wire clk,rst_n,
 input wire s_valid,output wire s_ready,input wire[127:0]s_data,
 output wire m_valid,input wire m_ready,output wire[47:0]m_pair
);
 reg[127:0]data;reg[1:0]index;reg valid;
 wire pop=m_valid&&m_ready;
 assign s_ready=rst_n&&(!valid||(pop&&index==3));
 assign m_valid=rst_n&&valid;
 wire[31:0]pair=data[index*32+:32];
 function automatic[23:0]rgb(input[15:0]p);
  rgb={{p[4:0],p[4:2]},{p[10:5],p[10:9]},{p[15:11],p[15:13]}};
 endfunction
 assign m_pair={rgb(pair[31:16]),rgb(pair[15:0])};
 always@(posedge clk)begin
  if(!rst_n)begin valid<=0;index<=0;end
  else begin
   if(pop)begin if(index==3)valid<=0;else index<=index+1'b1;end
   if(s_valid&&s_ready)begin data<=s_data;valid<=1;index<=0;end
  end
 end
endmodule
