// SPDX-License-Identifier: CERN-OHL-P-2.0
// Copyright (C) 2026 Xiao Jun
// Source Location: https://github.com/dogson50/ddr-multichannel-dma

`timescale 1ns / 1ps

module WFIFO_VIDEO#(
parameter   W0_DSIZEBITS=0,
parameter   W0_WR_DATA_COUNT_WIDTH=0,
parameter   W0_DATAWIDTH=0,
parameter   AXI_DATA_WIDTH=256,
parameter   ENABLE_VSYNC=1,
parameter   W0YBUF_SIZE=3,
parameter   W0Y_BURST_TIMES=0,
parameter   W0_XDIV=0,
parameter   W0X_BURST_ADDR_INC=0,
parameter   W0X_LAST_ADDR_INC=0,
parameter   FDMA_W0X_BURST=0,
parameter   W0_XSIZE=0,
parameter   W0_YSIZE=0,
parameter   W0_RD_DATA_COUNT_WIDTH=0,
parameter   W0FIFO_DEPTH=0,
parameter   WDDDR_mode=0,
parameter   PACKET_MODE=0
)(
input I_ui_clk,
input I_ui_rstn,
input I_abort_toggle,
output reg O_abort_done_toggle,
output [AXI_DATA_WIDTH-1:0] O_fdma_w0data,
input I_fdma_w0valid,
input [3:0]ddr_write_mode,
output reg  [1 : 0]   W0_MS,
output reg  [W0_DSIZEBITS-1'b1:0]   W0_addr,
output reg [7 : 0]   O_fdma_w0bufn,
output reg   W0_REQ,
output reg  [1 :0] W0_MS_r,
input  I_fdma_wbusy,
input  wire            I_W0_en,        // 写入使能 (来自传感器)
input  wire            I_W0_wclk,      // 写入 FIFO 时钟 (传感器时钟)
input  wire            I_W0_tuser,     // 写入帧头标志 (1=帧头, 0=数据)
input  wire            I_W0_tvalid,    // 写入数据有效
input  wire [W0_DATAWIDTH-1:0] I_W0_tdata,  // 写入数据
input  wire            I_W0_tlast,     // 写入帧尾标志
output wire            O_W0_tready,    // 写入 FIFO 准备就绪 (始终为 1)
output reg [7:0]       O_W0_sync_cnt,  // 写入缓冲区同步计数器 (用于帧同步)
input  wire [7:0]      I_W0_buf,      // 写入缓冲区索引 (来自 FDMA)
output reg             O_W0_frame_done,
output reg [7:0]       O_W0_frame_bufn,
output wire            O_diag_flush,
output wire            O_diag_full,
output wire [31:0]     O_diag_input,
output wire [31:0]     O_diag_state
);
localparam    S_IDLE  = 2'd0;
localparam    S_RST   = 2'd1;
localparam    S_DATA1 = 2'd2;
localparam    S_DATA2 = 2'd3;
// In packet mode, the source gate stops writes before toggling abort. Stop
// new requests, let any already granted burst finish, then reset BOTH sides
// of the FIFO (including pack_cnt). A quiet guard covers the FDMA request to
// busy latency. Do not publish an aborted frame as a completed DDR buffer.
(* PAP_ASYNC_REG=1, syn_preserve=1, syn_keep=1 *) reg abort_meta_q,abort_sync_q;
reg abort_seen;
reg [1:0] abort_state;
reg [4:0] abort_count;
wire abort_event = PACKET_MODE && (abort_sync_q != abort_seen);
wire abort_busy = PACKET_MODE && ((abort_state != 0) || abort_event);
wire packet_fifo_reset = PACKET_MODE && (abort_state == 2);
always @(posedge I_ui_clk or negedge I_ui_rstn) begin
    if (!I_ui_rstn) begin
        abort_meta_q<=0;abort_sync_q<=0; abort_seen<=0; abort_state<=0; abort_count<=0;
        O_abort_done_toggle<=0;
    end else begin
        abort_meta_q<=I_abort_toggle;abort_sync_q<=abort_meta_q;
        case (abort_state)
            0: if (abort_event) begin
                abort_seen<=abort_sync_q; abort_state<=1; abort_count<=0;
            end
            1: if (I_fdma_wbusy) abort_count<=0;
               else if (abort_count==31) begin abort_state<=2; abort_count<=0; end
               else abort_count<=abort_count+1'b1;
            2: if (abort_count==31) begin abort_state<=3; abort_count<=0; end
               else abort_count<=abort_count+1'b1;
            3: if (abort_count==31) begin
                abort_state<=0; O_abort_done_toggle<=~O_abort_done_toggle;
            end else abort_count<=abort_count+1'b1;
        endcase
    end
end
wire                              W0_empty;

wire[W0_RD_DATA_COUNT_WIDTH-1 : 0] W0_rcnt;
reg [W0_RD_DATA_COUNT_WIDTH-1 : 0] W0_rcnt_r1,W0_rcnt_r2;
reg [8  : 0]                      w0rst_cnt;
reg                               w0fifo_rst_done;
reg                               w0fifo_rst_lock;


reg                               W0_tuser_r3,W0_tuser_r2, W0_tuser_r1;
reg                               W0_tvalid_r1;
reg                               W0_tlast_r1,W0_tlast_r2;
reg [W0_DATAWIDTH -1 : 0]          W0_tdata_r1;



reg [15:0]    W0_bcnt              = 0;


reg [3 : 0]   w0div_cnt            = 0;

wire   w0fifo_rst  = (w0rst_cnt >10) & (w0rst_cnt <80) ;

always @(posedge I_ui_clk) W0_MS_r <= W0_MS;
reg           W0_FIFO_Rst          = 0;
wire          W0_full_pro;
wire          O_W0_full;
assign        O_W0_tready = 1'b1;

wire   w0fifo_wen  = W0_tvalid_r1 & (PACKET_MODE || w0fifo_rst_done);
// Observe existing behavior only; do not change the FIFO/reset control.
assign O_diag_flush = I_W0_tuser && !W0_empty;
assign O_diag_full = O_W0_full && w0fifo_wen;
// Passive A127 witnesses: actual narrow writes at EOF and residual occupancy.
wire [W0_WR_DATA_COUNT_WIDTH-1:0] input_used;
wire [11:0] input_used_12 = input_used;
reg [19:0] input_pixels, input_at_eof;
wire [19:0] input_next = W0_tuser_r1 ? 20'd1 : input_pixels + 1'b1;
always @(posedge I_W0_wclk or negedge I_ui_rstn) begin
    if (!I_ui_rstn) begin input_pixels<=0; input_at_eof<=0; end
    else if (w0fifo_wen && !O_W0_full) begin
        input_pixels<=input_next;
        if (W0_tlast_r1) input_at_eof<=input_next;
    end
end
wire [9:0] read_used_10 = W0_rcnt;
assign O_diag_input = {input_used_12,input_at_eof};
assign O_diag_state = {abort_state,I_fdma_wbusy,W0_empty,W0_MS,W0_bcnt,read_used_10};
reg          w0fifo_rst_done_r1 = 1'b0, w0fifo_rst_done_r2 = 1'b0, w0fifo_rst_done_r3 = 1'b0;
(* PAP_ASYNC_REG=1, syn_preserve=1 *) reg w0fs_r1,w0fs_r2;
reg w0fs_r3,w0fs_r4;

wire            w0_fs;
assign          w0_fs              = {w0fs_r4,w0fs_r3} == 2'b10 ? 1 : 0;







always @(posedge I_W0_wclk) begin
              W0_tuser_r1        <= I_W0_tuser;
              W0_tuser_r2        <= W0_tuser_r1;
              W0_tlast_r1        <= I_W0_tlast;
              W0_tlast_r2        <= W0_tlast_r1;
              W0_tvalid_r1       <= I_W0_tvalid;
              W0_tdata_r1        <= I_W0_tdata;
              W0_tuser_r3        <= W0_tuser_r2|W0_tuser_r1|I_W0_tuser;
end





always @(posedge I_W0_wclk or negedge I_ui_rstn) begin
  if (~I_ui_rstn) begin
              w0rst_cnt          <= 0;
              w0fifo_rst_done    <= 0;
              w0fifo_rst_lock    <= 0;
  end
  else if(I_W0_tuser & (W0_empty == 1'b0)) begin
              w0fifo_rst_lock    <= 1;
              w0fifo_rst_done    <= 0;
              w0rst_cnt          <= 0;
  end
  else if(w0fifo_rst_lock & (w0rst_cnt[8] == 0))
              w0rst_cnt          <= w0rst_cnt + 1'b1;
  else if(W0_MS == S_IDLE & I_W0_tuser)begin
              w0rst_cnt          <= 0;
              w0fifo_rst_done    <= 1;
              w0fifo_rst_lock    <= 0;
  end
end






always @(posedge I_ui_clk) begin
              w0fifo_rst_done_r1 <= w0fifo_rst_done;
              w0fifo_rst_done_r2 <= w0fifo_rst_done_r1;
end


always @(posedge I_ui_clk) begin
              w0fs_r1            <= W0_tuser_r3;
              w0fs_r2            <= w0fs_r1;
              w0fs_r3            <= w0fs_r2;
              w0fs_r4            <= w0fs_r3;
end




always @(posedge I_ui_clk)begin
              W0_rcnt_r1           <= W0_rcnt;
              W0_rcnt_r2           <= W0_rcnt_r1;
end

always @(posedge I_ui_clk) W0_REQ <= !abort_busy && (W0_rcnt_r2 > FDMA_W0X_BURST - 1);





always @(posedge I_ui_clk) begin
  if (!I_ui_rstn) begin
              W0_MS              <= S_IDLE;
              W0_FIFO_Rst        <= 0;
              W0_addr            <= 0;
              O_W0_sync_cnt      <= 0;
              W0_bcnt            <= 0;
              w0div_cnt          <= 0;
              O_fdma_w0bufn      <= 0;
              O_W0_frame_done    <= 1'b0;
              O_W0_frame_bufn    <= 8'd0;
    end else begin
              O_W0_frame_done    <= 1'b0;
      if (abort_busy) begin
          W0_MS<=S_IDLE; W0_addr<=0; W0_bcnt<=0; w0div_cnt<=0;
      end else case (W0_MS)
        S_IDLE: begin
              W0_addr            <= 0;
              W0_bcnt            <= 0;
              w0div_cnt          <= 0;
          if((I_W0_en & ((PACKET_MODE || w0fifo_rst_done_r2) & w0_fs) )) begin
            if (O_W0_sync_cnt < W0YBUF_SIZE)
              O_W0_sync_cnt      <= O_W0_sync_cnt + 1'b1;
            else
              O_W0_sync_cnt      <= 0;
              W0_MS              <= S_RST;
          end
        end
        S_RST:begin
              O_fdma_w0bufn      <= I_W0_buf;
              W0_MS              <= S_DATA1;
        end
        S_DATA1: begin
          if (!PACKET_MODE && w0fifo_rst_done_r1 == 1'b0)
              W0_MS              <= S_IDLE;
          else if (I_fdma_wbusy == 1'b1&&ddr_write_mode==WDDDR_mode) begin
              W0_MS              <= S_DATA2;
          end
        end
        S_DATA2: begin
          if (I_fdma_wbusy == 1'b0&&ddr_write_mode==WDDDR_mode) begin
            if (W0_bcnt == W0Y_BURST_TIMES - 1'b1) begin
              O_W0_frame_done    <= 1'b1;
              O_W0_frame_bufn    <= O_fdma_w0bufn;
              W0_MS              <= S_IDLE;
            end else begin
              if(w0div_cnt < W0_XDIV - 1'b1)begin
                W0_addr          <= W0_addr + W0X_BURST_ADDR_INC;
                w0div_cnt        <= w0div_cnt + 1'b1;
              end else begin
                W0_addr          <= W0_addr + W0X_LAST_ADDR_INC;
                w0div_cnt        <= 0;
              end
                W0_bcnt          <= W0_bcnt + 1'b1;
                W0_MS            <= S_DATA1;
            end
          end
        end
        default: W0_MS           <= S_IDLE;
      endcase
    end
end




sfifo #(
.DATA_WIDTH_W(W0_DATAWIDTH),
.DATA_WIDTH_R(AXI_DATA_WIDTH),
.ADDR_WIDTH_W(W0_WR_DATA_COUNT_WIDTH),
.ADDR_WIDTH_R(W0_RD_DATA_COUNT_WIDTH),
.AL_FULL_NUM(W0FIFO_DEPTH-2),
.AL_EMPTY_NUM(2),
.SHOW_AHEAD_EN(1'b1) ,
.OUTREG_EN ("NOREG")
) w0_ISPbuf_fifo (
.rst          ((I_ui_rstn == 1'b0) | (PACKET_MODE ? packet_fifo_reset : w0fifo_rst)),
.clkw         (I_W0_wclk                         ),
.we           (w0fifo_wen                        ),
.di           (W0_tdata_r1                       ),
.full_flag    (O_W0_full                         ),
.afull        (W0_full_pro                       ),
.clkr         (I_ui_clk                         ),
.re           (I_fdma_w0valid                    ),
.dout         (O_fdma_w0data                     ),
.empty_flag   (W0_empty                          ),
.rdusedw      (W0_rcnt                           ),
.wrusedw      (input_used                        )
);



endmodule
