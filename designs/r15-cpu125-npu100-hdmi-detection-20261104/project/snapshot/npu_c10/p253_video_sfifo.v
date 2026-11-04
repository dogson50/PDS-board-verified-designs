// SPDX-License-Identifier: CERN-OHL-P-2.0
// Copyright (C) 2026 Xiao Jun
// Source Location: https://github.com/dogson50/ddr-multichannel-dma

`timescale 1ns/1ps
// Simple async FIFO with optional width conversion (pack/unpack).
module p253_video_sfifo #(
  parameter integer VIDEO_SPLIT_RAM=0,
  parameter integer VIDEO_COMPACT_UNPACK=0,
  parameter integer DATA_WIDTH_W = 32,
  parameter integer DATA_WIDTH_R = 32,
  parameter integer ADDR_WIDTH_W = 8,
  parameter integer ADDR_WIDTH_R = 8,
  parameter integer AL_FULL_NUM  = 0,
  parameter integer AL_EMPTY_NUM = 0,
  parameter integer SHOW_AHEAD_EN = 1,
  parameter integer SYNC_READ_RESET = 0,
  parameter         OUTREG_EN = "NOREG",
  parameter integer RD_COUNT_EXTRA_BITS = 0
) (
  input  wire                         rst,
  input  wire                         clkw,
  input  wire                         we,
  input  wire [DATA_WIDTH_W-1:0]      di,
  output wire                         full_flag,
  output wire                         afull,
  input  wire                         clkr,
  input  wire                         re,
  output wire [DATA_WIDTH_R-1:0]      dout,
  output wire                         empty_flag,
  output wire [ADDR_WIDTH_R+RD_COUNT_EXTRA_BITS-1:0] rdusedw,
  output wire [ADDR_WIDTH_W-1:0]      wrusedw
);

  function integer clog2;
    input integer value;
    integer i;
    begin
      clog2 = 0;
      for (i = value - 1; i > 0; i = i >> 1)
        clog2 = clog2 + 1;
    end
  endfunction

  localparam integer WIDE_W = (DATA_WIDTH_W >= DATA_WIDTH_R) ? DATA_WIDTH_W : DATA_WIDTH_R;
  localparam integer NARROW_W = (DATA_WIDTH_W >= DATA_WIDTH_R) ? DATA_WIDTH_R : DATA_WIDTH_W;
  localparam integer RATIO = (WIDE_W / NARROW_W);
  localparam integer RD_RATIO = (DATA_WIDTH_R < DATA_WIDTH_W) ? RATIO : 1;
  localparam integer FIFO_AW = (DATA_WIDTH_W >= DATA_WIDTH_R) ? ADDR_WIDTH_W : ADDR_WIDTH_R;
  localparam integer DEPTH = (1 << FIFO_AW);
  localparam integer CNT_AW = (RATIO <= 1) ? 1 : clog2(RATIO);
  localparam integer USED_AW = (ADDR_WIDTH_W >= ADDR_WIDTH_R) ? ADDR_WIDTH_W : ADDR_WIDTH_R;

  // --------------------------------------------------------------------------
  // Core async FIFO for wide words.
  // --------------------------------------------------------------------------
  (* syn_ramstyle="block_ram" *) reg [WIDE_W-1:0] mem [0:DEPTH-1];
  (* syn_ramstyle="block_ram" *) reg [127:0] video_low [0:DEPTH-1];
  (* syn_ramstyle="lut_ram" *) reg [127:0] video_high [0:DEPTH-1];

  reg [FIFO_AW:0] wptr_bin;
  reg [FIFO_AW:0] wptr_gray;
  reg [FIFO_AW:0] rptr_bin;
  reg [FIFO_AW:0] rptr_gray;
  reg             fifo_full_r;

  (* ASYNC_REG = "TRUE" *) reg [FIFO_AW:0] rptr_gray_wsync1, rptr_gray_wsync2;
  (* ASYNC_REG = "TRUE" *) reg [FIFO_AW:0] wptr_gray_rsync1, wptr_gray_rsync2;

  wire [FIFO_AW:0] wptr_bin_inc   = wptr_bin + {{FIFO_AW{1'b0}}, 1'b1};
  wire [FIFO_AW:0] rptr_bin_next  = rptr_bin + {{FIFO_AW{1'b0}}, 1'b1};
  wire [FIFO_AW:0] rptr_gray_next = (rptr_bin_next >> 1) ^ rptr_bin_next;

  wire fifo_full  = fifo_full_r;
  wire fifo_empty = (rptr_gray == wptr_gray_rsync2);

  function [FIFO_AW:0] gray2bin;
    input [FIFO_AW:0] g;
    integer i;
    begin
      gray2bin[FIFO_AW] = g[FIFO_AW];
      for (i = FIFO_AW-1; i >= 0; i = i - 1)
        gray2bin[i] = gray2bin[i+1] ^ g[i];
    end
  endfunction

  // --------------------------------------------------------------------------
  // Write-side packer (narrow -> wide) if needed.
  // --------------------------------------------------------------------------
  reg [CNT_AW-1:0] pack_cnt;
  reg [WIDE_W-1:0] pack_reg;

  wire pack_last = (RATIO <= 1) ? 1'b1 : (pack_cnt == (RATIO - 1));

  wire wr_accept = we && !full_flag;
  wire fifo_wr_en = (DATA_WIDTH_W >= DATA_WIDTH_R)
                      ? (we && !fifo_full_r)
                      : (wr_accept && pack_last);
  wire [FIFO_AW:0] wptr_bin_next = fifo_wr_en ? wptr_bin_inc : wptr_bin;
  wire [FIFO_AW:0] wptr_gray_next = (wptr_bin_next >> 1) ^ wptr_bin_next;
  wire fifo_full_next =
      (wptr_gray_next == {~rptr_gray_wsync2[FIFO_AW:FIFO_AW-1], rptr_gray_wsync2[FIFO_AW-2:0]});
  reg [WIDE_W-1:0] pack_next;
  integer pack_i;

  always @(*) begin
    pack_next = pack_reg;
    if (DATA_WIDTH_W < DATA_WIDTH_R) begin
      for (pack_i = 0; pack_i < RATIO; pack_i = pack_i + 1) begin
        if (pack_cnt == pack_i)
          pack_next[(pack_i * DATA_WIDTH_W) +: DATA_WIDTH_W] = di;
      end
    end
  end

  wire [WIDE_W-1:0] fifo_wr_data = (DATA_WIDTH_W >= DATA_WIDTH_R) ? di : pack_next;

  always @(posedge clkw or posedge rst) begin
    if (rst) begin
      pack_cnt <= {CNT_AW{1'b0}};
      pack_reg <= {WIDE_W{1'b0}};
    end else if (DATA_WIDTH_W < DATA_WIDTH_R) begin
      if (wr_accept) begin
        pack_reg <= pack_last ? {WIDE_W{1'b0}} : pack_next;
        if (pack_last)
          pack_cnt <= {CNT_AW{1'b0}};
        else
          pack_cnt <= pack_cnt + 1'b1;
      end
    end
  end

  // Write pointer/memory update.
  always @(posedge clkw) begin
    if (fifo_wr_en) begin
      if (VIDEO_SPLIT_RAM) begin
        video_low[wptr_bin[FIFO_AW-1:0]] <= fifo_wr_data[127:0];
        video_high[wptr_bin[FIFO_AW-1:0]] <= fifo_wr_data[255:128];
      end else mem[wptr_bin[FIFO_AW-1:0]] <= fifo_wr_data;
    end
  end

  always @(posedge clkw or posedge rst) begin
    if (rst) begin
      wptr_bin  <= {(FIFO_AW+1){1'b0}};
      wptr_gray <= {(FIFO_AW+1){1'b0}};
      fifo_full_r <= 1'b0;
    end else begin
      if (fifo_wr_en) begin
        wptr_bin  <= wptr_bin_next;
        wptr_gray <= wptr_gray_next;
      end
      fifo_full_r <= fifo_full_next;
    end
  end

  always @(posedge clkw or posedge rst) begin
    if (rst) begin
      rptr_gray_wsync1 <= {(FIFO_AW+1){1'b0}};
      rptr_gray_wsync2 <= {(FIFO_AW+1){1'b0}};
    end else begin
      rptr_gray_wsync1 <= rptr_gray;
      rptr_gray_wsync2 <= rptr_gray_wsync1;
    end
  end

  // --------------------------------------------------------------------------
  // Read-side prefetch + unpack (wide -> narrow) if needed.
  //
  // RD_RATIO <= 1 (pack or equal-width):
  //   Show-ahead via BRAM address offset, same pattern as udp_pkg_buf.
  //   BRAM always enabled, address = rptr + (re && !empty).
  //   dout = fifo_dout (1-cycle registered BRAM output).
  //
  // RD_RATIO > 1 (unpack):
  //   Two wide-word holding registers are used.  While buf_word is being
  //   serialized, next_word is prefetched from the BRAM.  On the final narrow
  //   beat the two registers swap atomically, so a continuously-ready sink sees
  //   one narrow word every clkr cycle rather than the old 8-valid/2-empty
  //   pattern (for a 256-to-32 conversion).
  // --------------------------------------------------------------------------
  wire reset_read;
  generate if(SYNC_READ_RESET!=0)begin:g_sync_read_reset
    // Asynchronous assertion, two destination edges before release.
    // Only the raw synchronizer reset pins are excepted; final reset Q is timed.
    (* ASYNC_REG="TRUE", syn_preserve=1 *) reg[1:0]rd_reset_pipe;
    always @(posedge clkr or posedge rst)
      if(rst)rd_reset_pipe<=2'b11;
      else rd_reset_pipe<={rd_reset_pipe[0],1'b0};
    assign reset_read=rd_reset_pipe[1];
  end else begin:g_original_read_reset
    assign reset_read=rst;
  end endgenerate
  reg [WIDE_W-1:0] fifo_dout;
  reg [WIDE_W-1:0] buf_word;
  reg [WIDE_W-1:0] next_word;
  reg [CNT_AW-1:0] buf_index;
  reg              buf_valid;
  reg              next_valid;
  reg              prefetch_pending;
  reg              rd_empty_r;

  // ---- RD_RATIO <= 1 : show-ahead BRAM addressing ----
  wire              rd_empty   = (RD_RATIO <= 1) ? rd_empty_r : fifo_empty;
  wire              rd_consume = re && !rd_empty;     // valid read this cycle

  // At most two wide words may be resident or reserved by an in-flight BRAM
  // read.  A pending read returns through fifo_dout on the following clkr edge.
  wire [1:0]        unpack_reserved = {1'b0, buf_valid} +
                                      {1'b0, next_valid} +
                                      {1'b0, prefetch_pending};
  (* syn_preserve=1 *) reg compact_last;
  wire unpack_last=buf_valid && re && compact_last;
  wire unpack_move=prefetch_pending && (!buf_valid || unpack_last);
  wire              fifo_rd_en = VIDEO_COMPACT_UNPACK
                                   ? (!fifo_empty && (!prefetch_pending || unpack_move))
                                   : (RD_RATIO > 1)
                                   ? ((unpack_reserved < 2) && !fifo_empty)
                                   : 1'b1;  // BRAM always enabled in show-ahead
  wire [FIFO_AW-1:0] bram_rd_addr_cur  = rptr_bin[FIFO_AW-1:0];
  wire [FIFO_AW-1:0] bram_rd_addr_next = rptr_bin_next[FIFO_AW-1:0];
  (* syn_keep=1 *) wire [FIFO_AW-1:0] read_carry;
  wire [FIFO_AW-1:0] bram_rd_addr;
  assign read_carry[0]=1'b1;
  for(genvar read_bit=1;read_bit<FIFO_AW;read_bit=read_bit+1)begin:read_prefix
    assign read_carry[read_bit]=&rptr_bin[read_bit-1:0];
  end
  for(genvar read_bit=0;read_bit<FIFO_AW;read_bit=read_bit+1)begin:read_address_bits
    assign bram_rd_addr[read_bit]=rptr_bin[read_bit] ^
        ((RD_RATIO<=1) && rd_consume && read_carry[read_bit]);
  end

  always @(posedge clkr) begin
    if (fifo_rd_en)
      if (VIDEO_SPLIT_RAM)
        fifo_dout <= {video_high[bram_rd_addr],video_low[bram_rd_addr]};
      else fifo_dout <= mem[bram_rd_addr];
  end

  generate if (VIDEO_COMPACT_UNPACK && RD_RATIO>1) begin:g_compact_unpack
    // fifo_dout itself holds the look-ahead word. On a transfer edge the RAM
    // can replace it while the current-word register captures its old value.
    always @(posedge clkr) begin
      if (!reset_read && unpack_move) buf_word<=fifo_dout;
    end
    always @(posedge clkr or posedge reset_read) begin
      if (reset_read) begin
        rptr_bin<=0; rptr_gray<=0;
        wptr_gray_rsync1<=0; wptr_gray_rsync2<=0;
        buf_index<=0; buf_valid<=0; prefetch_pending<=0; compact_last<=0;
      end else begin
        wptr_gray_rsync1<=wptr_gray;
        wptr_gray_rsync2<=wptr_gray_rsync1;
        if (fifo_rd_en) begin
          rptr_bin<=rptr_bin_next; rptr_gray<=rptr_gray_next;
        end
        case ({fifo_rd_en,unpack_move})
          2'b10:prefetch_pending<=1;
          2'b01:prefetch_pending<=0;
          default:;
        endcase
        if (unpack_move) begin buf_valid<=1; buf_index<=0; compact_last<=0; end
        else if (buf_valid && re) begin
          if (unpack_last) begin buf_valid<=0; buf_index<=0; compact_last<=0; end
          else begin buf_index<=buf_index+1'b1; compact_last<=buf_index==RD_RATIO-2; end
        end
      end
    end
    always @* begin next_valid=1'b0; rd_empty_r=1'b1; end
  end else begin:g_original_unpack
  always @(posedge clkr or posedge reset_read) begin
    if (reset_read) begin
      rptr_bin          <= {(FIFO_AW+1){1'b0}};
      rptr_gray         <= {(FIFO_AW+1){1'b0}};
      wptr_gray_rsync1  <= {(FIFO_AW+1){1'b0}};
      wptr_gray_rsync2  <= {(FIFO_AW+1){1'b0}};
      buf_word          <= {WIDE_W{1'b0}};
      next_word         <= {WIDE_W{1'b0}};
      buf_index         <= {CNT_AW{1'b0}};
      buf_valid         <= 1'b0;
      next_valid        <= 1'b0;
      prefetch_pending  <= 1'b0;
      rd_empty_r        <= 1'b1;
    end else begin
      wptr_gray_rsync1 <= wptr_gray;
      wptr_gray_rsync2 <= wptr_gray_rsync1;

      // ---- read-pointer advance ----
      if (RD_RATIO <= 1) begin
        if (rd_consume) begin
          rptr_bin   <= rptr_bin_next;
          rptr_gray  <= rptr_gray_next;
          rd_empty_r <= (rptr_gray_next == wptr_gray_rsync2);
        end else begin
          rd_empty_r <= fifo_empty;
        end
      end else begin
        // One-cycle synchronous-BRAM request pipeline.  A returning word and a
        // new request may occur on the same edge.
        prefetch_pending <= fifo_rd_en;
        if (fifo_rd_en) begin
          rptr_bin  <= rptr_bin_next;
          rptr_gray <= rptr_gray_next;
        end
      end

      // ---- data-path / valid ----
      if (RD_RATIO <= 1) begin
        // empty_flag is maintained by rd_empty_r; no unpack state is used.
      end else if (prefetch_pending) begin
        // First apply any narrow-word consumption, then place the returning
        // wide word in the slot made free by that consumption.  The special
        // final-beat cases are what make the word boundary bubble-free.
        if (!buf_valid) begin
          buf_word  <= fifo_dout;
          buf_index <= {CNT_AW{1'b0}};
          buf_valid <= 1'b1;
        end else if (re && (buf_index == (RD_RATIO - 1))) begin
          buf_index <= {CNT_AW{1'b0}};
          buf_valid <= 1'b1;
          if (next_valid) begin
            buf_word   <= next_word;
            next_word  <= fifo_dout;
            next_valid <= 1'b1;
          end else begin
            buf_word   <= fifo_dout;
            next_valid <= 1'b0;
          end
        end else begin
          // A pending return is normally the look-ahead word.  If re is high,
          // the current narrow-word index advances in the same cycle.
          if (!next_valid) begin
            next_word  <= fifo_dout;
            next_valid <= 1'b1;
          end
          if (buf_valid && re)
            buf_index <= buf_index + 1'b1;
        end
      end else if (buf_valid && re) begin
        if (buf_index == (RD_RATIO - 1)) begin
          buf_index <= {CNT_AW{1'b0}};
          if (next_valid) begin
            buf_word   <= next_word;
            buf_valid  <= 1'b1;
            next_valid <= 1'b0;
          end else begin
            buf_valid <= 1'b0;
          end
        end else begin
          buf_index <= buf_index + 1'b1;
        end
      end
    end
  end

  end endgenerate

  // --------------------------------------------------------------------------
  // Status and outputs.
  // --------------------------------------------------------------------------
  wire [USED_AW:0] used_wide_w =
    {{(USED_AW-FIFO_AW){1'b0}}, wptr_bin} - {{(USED_AW-FIFO_AW){1'b0}}, gray2bin(rptr_gray_wsync2)};
  wire [USED_AW:0] used_wide_r =
    {{(USED_AW-FIFO_AW){1'b0}}, gray2bin(wptr_gray_rsync2)} - {{(USED_AW-FIFO_AW){1'b0}}, rptr_bin};

  wire [USED_AW:0] used_wr_words = (DATA_WIDTH_W >= DATA_WIDTH_R)
                                    ? used_wide_w
                                    : (used_wide_w * RATIO + pack_cnt);

  // rdusedw: for RD_RATIO<=1 the BRAM-address show-ahead has no extra
  // pipeline buffer (dout = fifo_dout, always one word in flight that
  // used_wide_r already accounts for), so no buf_valid correction needed.
  wire [USED_AW:0] used_rd_words = (DATA_WIDTH_R >= DATA_WIDTH_W)
                                    ? used_wide_r
                                    : (used_wide_r * RATIO +
                                       (buf_valid ? (RATIO - buf_index) : 0) +
                                       (next_valid ? RATIO : 0) +
                                       (prefetch_pending ? RATIO : 0));

  wire [ADDR_WIDTH_W-1:0] used_wr_words_ext = used_wr_words;
  wire [ADDR_WIDTH_R+RD_COUNT_EXTRA_BITS-1:0] used_rd_words_ext = used_rd_words;

  assign wrusedw   = used_wr_words_ext;
  assign rdusedw   = used_rd_words_ext;

  assign full_flag = (DATA_WIDTH_W < DATA_WIDTH_R) ? (fifo_full && pack_last) : fifo_full;

  assign afull = (AL_FULL_NUM == 0) ? full_flag
               : (used_wide_w >= (DEPTH - AL_FULL_NUM));

  // empty_flag: combinatorial from fifo_empty when RD_RATIO<=1 (show-ahead),
  //             registered via buf_valid for the unpack path.
  assign empty_flag = (RD_RATIO <= 1) ? rd_empty_r : ~buf_valid;

  // dout: fifo_dout for RD_RATIO<=1 (single-cycle pipeline),
  //       buf_word with index slicing for the unpack path.
  assign dout = (RD_RATIO <= 1)
                  ? fifo_dout[DATA_WIDTH_R-1:0]
                  : ((DATA_WIDTH_R == WIDE_W)
                      ? buf_word[DATA_WIDTH_R-1:0]
                      : buf_word[(buf_index * DATA_WIDTH_R) +: DATA_WIDTH_R]);

endmodule
