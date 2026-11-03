// SPDX-License-Identifier: BSD-3-Clause
// Boot SRAM for the CPU instruction and data AXI ports.
//
// The CPU sees one logical address window (SOC_BOOT_BASE_ADDR through
// SOC_BOOT_LIMIT_ADDR).  The implementation deliberately keeps two physical
// BRAM images: mem_i is the instruction copy and mem_d is the data copy.
// Every accepted D-side write updates both images, so an instruction written
// by the UART loader is immediately visible to the I-side fetch port.  This
// replication is required because a single FPGA BRAM cannot provide two
// independent read ports plus a write port with the desired inference pattern.
// Each AXI port permits one outstanding burst; I reads are read-only and D
// supports independent AW/W handshakes, including W arriving before AW.
// 中文说明：Boot 区是 I/D 共用的一份 64 KiB 存储。D 端先收集突发，
// 再每周期提交一个字，以保持单 RAM 写口；最后一个字写入后才产生 BVALID。

`include "soc_address_map.vh"

module soc_boot_sram #(
    parameter integer ADDR_WIDTH = 16,
    parameter integer DATA_WIDTH = 32,
    parameter INIT_FILE = ""
) (
    input wire clk_i,
    input wire rst_i,

    // Instruction read-only AXI port.
    input wire i_arvalid_i, output wire i_arready_o,
    input wire [31:0] i_araddr_i, input wire [3:0] i_arid_i,
    input wire [7:0] i_arlen_i, input wire [2:0] i_arsize_i,
    input wire [1:0] i_arburst_i,
    output wire i_rvalid_o, input wire i_rready_i,
    output wire [31:0] i_rdata_o, output wire [1:0] i_rresp_o,
    output wire [3:0] i_rid_o, output wire i_rlast_o,

    // Data AXI read/write port.
    input wire d_awvalid_i, output wire d_awready_o,
    input wire [31:0] d_awaddr_i, input wire [3:0] d_awid_i,
    input wire [7:0] d_awlen_i, input wire [2:0] d_awsize_i,
    input wire [1:0] d_awburst_i,
    input wire d_wvalid_i, output wire d_wready_o,
    input wire [31:0] d_wdata_i, input wire [3:0] d_wstrb_i,
    input wire d_wlast_i,
    output wire d_bvalid_o, input wire d_bready_i,
    output wire [1:0] d_bresp_o, output wire [3:0] d_bid_o,
    input wire d_arvalid_i, output wire d_arready_o,
    input wire [31:0] d_araddr_i, input wire [3:0] d_arid_i,
    input wire [7:0] d_arlen_i, input wire [2:0] d_arsize_i,
    input wire [1:0] d_arburst_i,
    output wire d_rvalid_o, input wire d_rready_i,
    output wire [31:0] d_rdata_o, output wire [1:0] d_rresp_o,
    output wire [3:0] d_rid_o, output wire d_rlast_o
);
    localparam integer WORDS = (1 << ADDR_WIDTH) / 4;
    // Keep the intended implementation explicit.  The read ports below are
    // synchronous (their data registers are loaded only on a clock edge),
    // which is the pattern required for PDS to infer the device BRAM.  An
    // asynchronous array read such as mem[address] in a continuous assign
    // makes the tool expand the 64 KiB image into LUT/DFF logic and can make
    // an otherwise routable SoC impossible to place and route.
    // Replicate the image so each physical copy is a conventional 1R1W BRAM:
    // the I side reads mem_i, the D side reads mem_d, and every D write keeps
    // both copies identical.  A single 2R1W array cannot map directly to the
    // device BRAM primitive.
    (* syn_ramstyle = "block_ram" *) reg [31:0] mem_i [0:WORDS-1];

    initial begin
        // Leave the array uninitialized for synthesis so the PDS elaborator
        // can infer block RAM without expanding a 16K-word reset loop.  A
        // simulation boot image can still be supplied through INIT_FILE.
        if (INIT_FILE != "") begin
            $readmemh(INIT_FILE, mem_i);

        end
    end

    function burst_ok;
        input [31:0] addr;
        input [7:0] len;
        input [2:0] size;
        input [1:0] burst;
        reg [32:0] last_addr;
        begin
            last_addr = {1'b0,addr} + {23'd0,len,2'b00} + 33'd3;
            burst_ok = (size == 3'd2) && (burst == 2'b01) &&
                       (addr[1:0] == 2'b00) &&
                       (addr >= `SOC_BOOT_BASE_ADDR) &&
                       (last_addr <= {1'b0,`SOC_BOOT_LIMIT_ADDR}) &&
                       ((len == 0) || (len == 8'd7));
        end
    endfunction

    reg i_rd_active_q, d_rd_active_q;
    reg [15:0] i_rd_addr_q, d_rd_addr_q;
    reg [7:0] i_rd_len_q, d_rd_len_q, i_rd_beat_q, d_rd_beat_q;
    // Precompute LAST at the same edge that changes beat/length. This does
    // not add a response stage; it removes the live comparator from RLAST.
    reg i_rd_last_q, d_rd_last_q;
    wire [7:0] i_rd_next_beat_w = i_rd_beat_q + 1'b1;
    wire [7:0] d_rd_next_beat_w = d_rd_beat_q + 1'b1;
    reg [3:0] i_rd_id_q, d_rd_id_q;
    reg i_rd_error_q, d_rd_error_q;
    reg [31:0] i_rdata_q;
    wire [31:0] d_rdata_q;

    reg d_aw_pending_q, d_w_done_q, d_write_active_q, d_bvalid_q;
    reg [15:0] d_awaddr_q;
    reg [7:0] d_awlen_q, d_w_count_q;
    reg [3:0] d_awid_q;
    reg d_write_error_q;
    reg [31:0] d_wdata_q [0:7];
    reg [3:0] d_wstrb_q [0:7];
    reg d_wlast_q [0:7];
    reg [1:0] d_bresp_q;
    reg [3:0] d_commit_idx_q;
    reg d_commit_read_q;
    wire [31:0] d_merge_old_q;
    reg [31:0] merged_word;

    wire i_ar_hs = i_arvalid_i && i_arready_o;
    wire d_ar_hs = d_arvalid_i && d_arready_o;
    wire d_aw_hs = d_awvalid_i && d_awready_o;
    wire d_w_hs = d_wvalid_i && d_wready_o;

    // One synchronous read expression per replicated image. Select the address
    // before the RAM, preserving the existing first-beat and subsequent-beat edges.
    wire [31:0] i_read_addr_w = i_ar_hs ? (i_araddr_i >> 2) :
                                      ((i_rd_addr_q >> 2) + i_rd_beat_q + 1'b1);
    // Precompute the next word on the same accepted-read edge. The first
    // RAM read still uses AR directly; no AXI response stage is added.
    reg [14:0] d_next_word_q;
    wire [31:0] d_read_addr_w = d_ar_hs ? (d_araddr_i >> 2) :
                                             {17'd0, d_next_word_q};
    always @(posedge clk_i or posedge rst_i) begin
        if (rst_i) d_next_word_q <= 0;
        else if (d_ar_hs)
            d_next_word_q <= {1'b0, d_araddr_i[15:2]} + 15'd1;
        else if (d_rd_active_q && d_rvalid_o && d_rready_i &&
                 !d_rlast_o && !d_rd_error_q)
            d_next_word_q <= d_next_word_q + 15'd1;
    end

    // Merge-read and commit-write are mutually exclusive original phases.
    // PortA serves that address; portB retains every independent D read edge.
    // Explicit saved-old forwarding prevents reliance on native cross-port behavior.
    wire[31:0]commit_word_w=(d_awaddr_q>>2)+d_commit_idx_q;
    wire d_take_w=d_ar_hs||(d_rd_active_q&&d_rvalid_o&&d_rready_i&&!d_rlast_o&&!d_rd_error_q);
    wire d_bad_w=d_ar_hs&&!burst_ok(d_araddr_i,d_arlen_i,d_arsize_i,d_arburst_i);
    wire d_collision_w=d_write_active_q&&(d_read_addr_w==commit_word_w);
    wire[31:0]dm_merge_w,dm_read_w;
    reg dm_seen_q,dm_zero_q,dm_forward_q;
    reg[31:0]dm_old_q;
    always@(posedge clk_i or posedge rst_i)begin
        if(rst_i)begin dm_seen_q<=0;dm_zero_q<=1;dm_forward_q<=0;dm_old_q<=0;end
        else begin
            if(d_commit_read_q)dm_seen_q<=1;
            if(d_take_w)begin
                dm_zero_q<=d_bad_w;dm_forward_q<=d_collision_w;
                dm_old_q<=d_merge_old_q;
            end
        end
    end
    assign d_merge_old_q=dm_seen_q?dm_merge_w:32'd0;
    assign d_rdata_q=dm_zero_q?32'd0:dm_forward_q?dm_old_q:dm_read_w;
    boot_shared_dmem #(.ADDR_WIDTH(ADDR_WIDTH),.INIT_FILE(INIT_FILE))d_image(
        .clk(clk_i),.merge_en(!rst_i&&d_commit_read_q),.write_en(!rst_i&&d_write_active_q),
        // Invalid/colliding reads are masked by the existing response
        // zero/old-value bypass. Reading speculatively removes that comparison
        // from BRAM CE without changing a response or a write edge.
        .read_en(!rst_i&&d_take_w),
        .commit_addr(commit_word_w[ADDR_WIDTH-3:0]),.read_addr(d_read_addr_w[ADDR_WIDTH-3:0]),
        .write_data(d_wdata_q[d_commit_idx_q]),.write_mask(d_wstrb_q[d_commit_idx_q]),
        .merge_data(dm_merge_w),.read_data(dm_read_w));

    assign i_arready_o = !i_rd_active_q;
    assign d_arready_o = !d_rd_active_q;
    assign i_rvalid_o = i_rd_active_q;
    assign d_rvalid_o = d_rd_active_q;
    // Registered read data is both the AXI response register and the BRAM
    // output register.  The first word is loaded when AR is accepted; each
    // subsequent word is loaded when the previous R beat is consumed.
    assign i_rdata_o = i_rd_error_q ? 32'b0 : i_rdata_q;
    assign d_rdata_o = d_rd_error_q ? 32'b0 : d_rdata_q;
    assign i_rresp_o = i_rd_error_q ? 2'b11 : 2'b00;
    assign d_rresp_o = d_rd_error_q ? 2'b11 : 2'b00;
    assign i_rid_o = i_rd_id_q;
    assign d_rid_o = d_rd_id_q;
    assign i_rlast_o = i_rd_last_q;
    assign d_rlast_o = d_rd_last_q;

    // AW and W are accepted independently.  The write response is generated
    // only after both channels have completed and every byte strobe is applied.
    assign d_awready_o = !d_aw_pending_q && !d_write_active_q;
    assign d_wready_o = !d_w_done_q && !d_write_active_q && (d_w_count_q < 8);
    assign d_bvalid_o = d_bvalid_q;
    assign d_bresp_o = d_bresp_q;
    assign d_bid_o = d_awid_q;

    always @(posedge clk_i or posedge rst_i) begin
        if (rst_i) begin
            i_rd_active_q <= 1'b0; d_rd_active_q <= 1'b0;
            i_rd_addr_q <= 0; d_rd_addr_q <= 0;
            i_rd_len_q <= 0; d_rd_len_q <= 0;
            i_rd_beat_q <= 0; d_rd_beat_q <= 0;
            i_rd_last_q <= 1'b1; d_rd_last_q <= 1'b1;
            i_rd_id_q <= 0; d_rd_id_q <= 0;
            i_rd_error_q <= 1'b0; d_rd_error_q <= 1'b0;
            i_rdata_q <= 32'b0;
            d_aw_pending_q <= 1'b0; d_w_done_q <= 1'b0;
            d_write_active_q <= 1'b0; d_bvalid_q <= 1'b0;
            d_awaddr_q <= 0; d_awlen_q <= 0;
            d_awid_q <= 0; d_w_count_q <= 0; d_write_error_q <= 1'b0;
            d_bresp_q <= 2'b00; d_commit_idx_q <= 0;
            d_commit_read_q <= 1'b0;
        end else begin
            if (i_ar_hs) begin
                i_rd_active_q <= 1'b1;
                i_rd_addr_q <= i_araddr_i;
                i_rd_len_q <= i_arlen_i;
                i_rd_beat_q <= 0;
                i_rd_last_q <= (8'd0 == i_arlen_i);
                i_rd_id_q <= i_arid_i;
                i_rd_error_q <= !burst_ok(i_araddr_i,i_arlen_i,i_arsize_i,i_arburst_i);
            end else if (i_rd_active_q && i_rvalid_o && i_rready_i && i_rlast_o)
                i_rd_active_q <= 1'b0;
            else if (i_rd_active_q && i_rvalid_o && i_rready_i) begin
                i_rd_beat_q <= i_rd_beat_q + 1'b1;
                i_rd_last_q <= (i_rd_next_beat_w == i_rd_len_q);
            end

            if (d_ar_hs) begin
                d_rd_active_q <= 1'b1;
                d_rd_addr_q <= d_araddr_i;
                d_rd_len_q <= d_arlen_i;
                d_rd_beat_q <= 0;
                d_rd_last_q <= (8'd0 == d_arlen_i);
                d_rd_id_q <= d_arid_i;
                d_rd_error_q <= !burst_ok(d_araddr_i,d_arlen_i,d_arsize_i,d_arburst_i);
            end else if (d_rd_active_q && d_rvalid_o && d_rready_i && d_rlast_o)
                d_rd_active_q <= 1'b0;
            else if (d_rd_active_q && d_rvalid_o && d_rready_i) begin
                d_rd_beat_q <= d_rd_beat_q + 1'b1;
                d_rd_last_q <= (d_rd_next_beat_w == d_rd_len_q);
            end

            if (i_ar_hs || (i_rd_active_q && i_rvalid_o && i_rready_i && !i_rlast_o && !i_rd_error_q)) begin
                if (i_ar_hs && !burst_ok(i_araddr_i,i_arlen_i,i_arsize_i,i_arburst_i))
                    i_rdata_q <= 32'b0;
                else if (d_write_active_q &&
                         (i_read_addr_w == ((d_awaddr_q >> 2) + d_commit_idx_q)))
                    // The RTL array read sees the pre-write value on an
                    // I/D same-address collision.  Make that BRAM semantic
                    // explicit because the mapped primitive's NORMAL_WRITE
                    // mode may return the newly written byte.
                    i_rdata_q <= d_merge_old_q;
                else
                    i_rdata_q <= mem_i[i_read_addr_w];
            end

            if (d_aw_hs) begin
                d_aw_pending_q <= 1'b1;
                d_awaddr_q <= d_awaddr_i;
                d_awlen_q <= d_awlen_i;
                d_awid_q <= d_awid_i;
                d_write_error_q <= !burst_ok(d_awaddr_i,d_awlen_i,d_awsize_i,d_awburst_i);
            end
            if (d_w_hs) begin
                d_wdata_q[d_w_count_q] <= d_wdata_i;
                d_wstrb_q[d_w_count_q] <= d_wstrb_i;
                d_wlast_q[d_w_count_q] <= d_wlast_i;
                if (d_wlast_i || (d_aw_pending_q && (d_w_count_q == d_awlen_q))) begin
                    d_w_done_q <= 1'b1;
                    d_w_count_q <= d_w_count_q + 1'b1;
                end else d_w_count_q <= d_w_count_q + 1'b1;
            end

            // Commit at most one word per cycle.  A burst is first collected,
            // then written sequentially, so the FPGA RAM sees one write port
            // instead of eight nonblocking writes in one clock edge.
            if (d_aw_pending_q && d_w_done_q && !d_write_active_q && !d_commit_read_q && !d_bvalid_q) begin
                d_bresp_q <= d_write_error_q ? 2'b11 : 2'b00;
                if (d_write_error_q)
                    d_bvalid_q <= 1'b1;
                else begin
                    d_commit_idx_q <= 0;
                    d_commit_read_q <= 1'b1;
                end
            end

            // Read the old word through the synchronous D-side BRAM before
            // applying byte strobes.  This extra cycle keeps both replicated
            // memories in a strict 1R1W inference template.
            if (d_commit_read_q) begin

                d_commit_read_q <= 1'b0;
                d_write_active_q <= 1'b1;
            end

            // All writes, including UART download writes, arrive through the
            // normal D AXI port.  Commit the merged word to both copies.
            if (d_write_active_q) begin
                // Same commit edge; native byte enables preserve all unstrobed bytes.
                if (d_wstrb_q[d_commit_idx_q][0]) begin
                    mem_i[(d_awaddr_q >> 2) + d_commit_idx_q][7:0] <= d_wdata_q[d_commit_idx_q][7:0];
                end
                if (d_wstrb_q[d_commit_idx_q][1]) begin
                    mem_i[(d_awaddr_q >> 2) + d_commit_idx_q][15:8] <= d_wdata_q[d_commit_idx_q][15:8];
                end
                if (d_wstrb_q[d_commit_idx_q][2]) begin
                    mem_i[(d_awaddr_q >> 2) + d_commit_idx_q][23:16] <= d_wdata_q[d_commit_idx_q][23:16];
                end
                if (d_wstrb_q[d_commit_idx_q][3]) begin
                    mem_i[(d_awaddr_q >> 2) + d_commit_idx_q][31:24] <= d_wdata_q[d_commit_idx_q][31:24];
                end
                if (d_commit_idx_q + 1'b1 >= d_w_count_q) begin
                    d_write_active_q <= 1'b0;
                    d_bvalid_q <= 1'b1;
                end else begin
                    d_commit_idx_q <= d_commit_idx_q + 1'b1;
                    d_commit_read_q <= 1'b1;
                    d_write_active_q <= 1'b0;
                end
            end

            if (d_bvalid_q && d_bready_i) begin
                d_bvalid_q <= 1'b0;
                d_aw_pending_q <= 1'b0;
                d_w_done_q <= 1'b0;
                d_w_count_q <= 0;
                d_commit_read_q <= 1'b0;
            end

        end
    end
endmodule

module boot_shared_dmem #(parameter ADDR_WIDTH=16,parameter INIT_FILE="")(
 input wire clk,input wire merge_en,write_en,read_en,
 input wire[ADDR_WIDTH-3:0]commit_addr,read_addr,input wire[31:0]write_data,input wire[3:0]write_mask,
 output wire[31:0]merge_data,read_data);
 localparam LOW=12,BANKS=1<<(ADDR_WIDTH-2-LOW);
 wire[31:0]ma[0:BANKS-1],rb[0:BANKS-1];
 reg[ADDR_WIDTH-3-LOW:0]merge_bank,read_bank;
 always@(posedge clk)begin
  if(merge_en)merge_bank<=commit_addr[ADDR_WIDTH-3:LOW];
  if(read_en)read_bank<=read_addr[ADDR_WIDTH-3:LOW];
 end
 assign merge_data=ma[merge_bank];assign read_data=rb[read_bank];
 for(genvar bank=0;bank<BANKS;bank++)begin:bank_mem
 wire[35:0]doa_0,dob_0;
 assign ma[bank][0+:8]={doa_0[0+:8]};
 assign rb[bank][0+:8]={dob_0[0+:8]};
 GTP_DRM36K_E1 #(.DATA_WIDTH_A(8),.DATA_WIDTH_B(8),.RAM_MODE("TRUE_DUAL_PORT"),
  .WRITE_MODE_A("NORMAL_WRITE"),.WRITE_MODE_B("NORMAL_WRITE"),.DOA_REG(0),.DOB_REG(0),
  .INIT_FILE(INIT_FILE==""?"NONE":INIT_FILE),.INIT_FORMAT("HEX"),.RAM_DATA_WIDTH(32),.RAM_ADDR_WIDTH(ADDR_WIDTH-2),
  .BLOCK_X(0),.BLOCK_Y(bank))ram_0(
  .DOA(doa_0),.DOB(dob_0),.DIA({27'd0,1'b0,write_data[0+:8]}),.DIB(36'd0),
  .ADDRA({1'b1,commit_addr[LOW-1:0],3'd0}),.ADDRB({1'b1,read_addr[LOW-1:0],3'd0}),
  .ADDRA_HOLD(1'b0),.ADDRB_HOLD(1'b0),.CSA(3'd0),.CSB(3'd0),
  .BWEA({7'd0,write_mask[0+:1]}),.BWEB(4'd0),
  .CLKA(clk),.CLKB(clk),.CEA((merge_en||(write_en&&write_mask[0]))&&(commit_addr[ADDR_WIDTH-3:LOW]==bank)),
  .CEB(read_en&&(read_addr[ADDR_WIDTH-3:LOW]==bank)),.WEA(write_en&&write_mask[0]),.WEB(1'b0),
  .ORCEA(1'b1),.ORCEB(1'b1),.RSTA(1'b0),.RSTB(1'b0),.CINA(1'b0),.CINB(1'b0),
  .INJECT_SBITERR(1'b0),.INJECT_DBITERR(1'b0));
 wire[35:0]doa_1,dob_1;
 assign ma[bank][8+:8]={doa_1[0+:8]};
 assign rb[bank][8+:8]={dob_1[0+:8]};
 GTP_DRM36K_E1 #(.DATA_WIDTH_A(8),.DATA_WIDTH_B(8),.RAM_MODE("TRUE_DUAL_PORT"),
  .WRITE_MODE_A("NORMAL_WRITE"),.WRITE_MODE_B("NORMAL_WRITE"),.DOA_REG(0),.DOB_REG(0),
  .INIT_FILE(INIT_FILE==""?"NONE":INIT_FILE),.INIT_FORMAT("HEX"),.RAM_DATA_WIDTH(32),.RAM_ADDR_WIDTH(ADDR_WIDTH-2),
  .BLOCK_X(1),.BLOCK_Y(bank))ram_1(
  .DOA(doa_1),.DOB(dob_1),.DIA({27'd0,1'b0,write_data[8+:8]}),.DIB(36'd0),
  .ADDRA({1'b1,commit_addr[LOW-1:0],3'd0}),.ADDRB({1'b1,read_addr[LOW-1:0],3'd0}),
  .ADDRA_HOLD(1'b0),.ADDRB_HOLD(1'b0),.CSA(3'd0),.CSB(3'd0),
  .BWEA({7'd0,write_mask[1+:1]}),.BWEB(4'd0),
  .CLKA(clk),.CLKB(clk),.CEA((merge_en||(write_en&&write_mask[1]))&&(commit_addr[ADDR_WIDTH-3:LOW]==bank)),
  .CEB(read_en&&(read_addr[ADDR_WIDTH-3:LOW]==bank)),.WEA(write_en&&write_mask[1]),.WEB(1'b0),
  .ORCEA(1'b1),.ORCEB(1'b1),.RSTA(1'b0),.RSTB(1'b0),.CINA(1'b0),.CINB(1'b0),
  .INJECT_SBITERR(1'b0),.INJECT_DBITERR(1'b0));
 wire[35:0]doa_2,dob_2;
 assign ma[bank][16+:8]={doa_2[0+:8]};
 assign rb[bank][16+:8]={dob_2[0+:8]};
 GTP_DRM36K_E1 #(.DATA_WIDTH_A(8),.DATA_WIDTH_B(8),.RAM_MODE("TRUE_DUAL_PORT"),
  .WRITE_MODE_A("NORMAL_WRITE"),.WRITE_MODE_B("NORMAL_WRITE"),.DOA_REG(0),.DOB_REG(0),
  .INIT_FILE(INIT_FILE==""?"NONE":INIT_FILE),.INIT_FORMAT("HEX"),.RAM_DATA_WIDTH(32),.RAM_ADDR_WIDTH(ADDR_WIDTH-2),
  .BLOCK_X(2),.BLOCK_Y(bank))ram_2(
  .DOA(doa_2),.DOB(dob_2),.DIA({27'd0,1'b0,write_data[16+:8]}),.DIB(36'd0),
  .ADDRA({1'b1,commit_addr[LOW-1:0],3'd0}),.ADDRB({1'b1,read_addr[LOW-1:0],3'd0}),
  .ADDRA_HOLD(1'b0),.ADDRB_HOLD(1'b0),.CSA(3'd0),.CSB(3'd0),
  .BWEA({7'd0,write_mask[2+:1]}),.BWEB(4'd0),
  .CLKA(clk),.CLKB(clk),.CEA((merge_en||(write_en&&write_mask[2]))&&(commit_addr[ADDR_WIDTH-3:LOW]==bank)),
  .CEB(read_en&&(read_addr[ADDR_WIDTH-3:LOW]==bank)),.WEA(write_en&&write_mask[2]),.WEB(1'b0),
  .ORCEA(1'b1),.ORCEB(1'b1),.RSTA(1'b0),.RSTB(1'b0),.CINA(1'b0),.CINB(1'b0),
  .INJECT_SBITERR(1'b0),.INJECT_DBITERR(1'b0));
 wire[35:0]doa_3,dob_3;
 assign ma[bank][24+:8]={doa_3[0+:8]};
 assign rb[bank][24+:8]={dob_3[0+:8]};
 GTP_DRM36K_E1 #(.DATA_WIDTH_A(8),.DATA_WIDTH_B(8),.RAM_MODE("TRUE_DUAL_PORT"),
  .WRITE_MODE_A("NORMAL_WRITE"),.WRITE_MODE_B("NORMAL_WRITE"),.DOA_REG(0),.DOB_REG(0),
  .INIT_FILE(INIT_FILE==""?"NONE":INIT_FILE),.INIT_FORMAT("HEX"),.RAM_DATA_WIDTH(32),.RAM_ADDR_WIDTH(ADDR_WIDTH-2),
  .BLOCK_X(3),.BLOCK_Y(bank))ram_3(
  .DOA(doa_3),.DOB(dob_3),.DIA({27'd0,1'b0,write_data[24+:8]}),.DIB(36'd0),
  .ADDRA({1'b1,commit_addr[LOW-1:0],3'd0}),.ADDRB({1'b1,read_addr[LOW-1:0],3'd0}),
  .ADDRA_HOLD(1'b0),.ADDRB_HOLD(1'b0),.CSA(3'd0),.CSB(3'd0),
  .BWEA({7'd0,write_mask[3+:1]}),.BWEB(4'd0),
  .CLKA(clk),.CLKB(clk),.CEA((merge_en||(write_en&&write_mask[3]))&&(commit_addr[ADDR_WIDTH-3:LOW]==bank)),
  .CEB(read_en&&(read_addr[ADDR_WIDTH-3:LOW]==bank)),.WEA(write_en&&write_mask[3]),.WEB(1'b0),
  .ORCEA(1'b1),.ORCEB(1'b1),.RSTA(1'b0),.RSTB(1'b0),.CINA(1'b0),.CINB(1'b0),
  .INJECT_SBITERR(1'b0),.INJECT_DBITERR(1'b0));
 end
endmodule
