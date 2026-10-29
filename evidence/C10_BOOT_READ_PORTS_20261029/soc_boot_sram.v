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
    (* syn_ramstyle = "block_ram" *) reg [31:0] mem_d [0:WORDS-1];
    initial begin
        // Leave the array uninitialized for synthesis so the PDS elaborator
        // can infer block RAM without expanding a 16K-word reset loop.  A
        // simulation boot image can still be supplied through INIT_FILE.
        if (INIT_FILE != "") begin
            $readmemh(INIT_FILE, mem_i);
            $readmemh(INIT_FILE, mem_d);
        end
    end

    function burst_ok;
        input [31:0] addr;
        input [7:0] len;
        input [2:0] size;
        input [1:0] burst;
        reg [32:0] last_addr;
        begin
            last_addr = {1'b0,addr} + (({25'b0,len}+1'b1) << size) - 1'b1;
            burst_ok = (size == 3'd2) && (burst == 2'b01) &&
                       (addr[1:0] == 2'b00) &&
                       (addr >= `SOC_BOOT_BASE_ADDR) &&
                       (last_addr <= {1'b0,`SOC_BOOT_LIMIT_ADDR}) &&
                       ((len == 0) || (len == 8'd7));
        end
    endfunction

    reg i_rd_active_q, d_rd_active_q;
    reg [31:0] i_rd_addr_q, d_rd_addr_q;
    reg [7:0] i_rd_len_q, d_rd_len_q, i_rd_beat_q, d_rd_beat_q;
    // Precompute LAST at the same edge that changes beat/length. This does
    // not add a response stage; it removes the live comparator from RLAST.
    reg i_rd_last_q, d_rd_last_q;
    wire [7:0] i_rd_next_beat_w = i_rd_beat_q + 1'b1;
    wire [7:0] d_rd_next_beat_w = d_rd_beat_q + 1'b1;
    reg [3:0] i_rd_id_q, d_rd_id_q;
    reg i_rd_error_q, d_rd_error_q;
    reg [31:0] i_rdata_q, d_rdata_q;

    reg d_aw_pending_q, d_w_done_q, d_write_active_q, d_bvalid_q;
    reg [31:0] d_awaddr_q;
    reg [7:0] d_awlen_q, d_w_count_q;
    reg [3:0] d_awid_q;
    reg d_write_error_q;
    reg [31:0] d_wdata_q [0:7];
    reg [3:0] d_wstrb_q [0:7];
    reg d_wlast_q [0:7];
    reg [1:0] d_bresp_q;
    reg [3:0] d_commit_idx_q;
    // Word address used by the serialized write-back engine.  Keeping this
    // address in a register avoids rebuilding (d_awaddr_q >> 2) + index on
    // every BRAM access.  The old expression created a long, high-fanout
    // address path in the integrated design.
    reg [31:0] d_commit_addr_q;
    reg d_commit_read_q;
    reg [31:0] d_merge_old_q;
    reg d_commit_write_q;
    reg [31:0] d_merged_word_q /* synthesis syn_preserve=1 */;
    reg [31:0] merged_word;

    wire i_ar_hs = i_arvalid_i && i_arready_o;
    wire d_ar_hs = d_arvalid_i && d_arready_o;
    wire d_aw_hs = d_awvalid_i && d_awready_o;
    wire d_w_hs = d_wvalid_i && d_wready_o;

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

    // AR and next-beat accesses are mutually exclusive on each AXI reader.
    // A single address mux avoids duplicating a full RAM for each source branch.
    wire i_mem_re = i_ar_hs ? burst_ok(i_araddr_i,i_arlen_i,i_arsize_i,i_arburst_i) :
        (i_rd_active_q && i_rready_i && !i_rlast_o && !i_rd_error_q);
    wire d_mem_re = d_ar_hs ? burst_ok(d_araddr_i,d_arlen_i,d_arsize_i,d_arburst_i) :
        (d_rd_active_q && d_rready_i && !d_rlast_o && !d_rd_error_q);
    wire [ADDR_WIDTH-3:0] i_mem_ra = i_ar_hs ? (i_araddr_i >> 2) :
        ((i_rd_addr_q >> 2) + i_rd_beat_q + 1'b1);
    wire [ADDR_WIDTH-3:0] d_mem_ra = d_ar_hs ? (d_araddr_i >> 2) :
        ((d_rd_addr_q >> 2) + d_rd_beat_q + 1'b1);

    always @(posedge clk_i or posedge rst_i) begin
        if (rst_i) begin
            i_rd_active_q <= 1'b0; d_rd_active_q <= 1'b0;
            i_rd_addr_q <= 0; d_rd_addr_q <= 0;
            i_rd_len_q <= 0; d_rd_len_q <= 0;
            i_rd_beat_q <= 0; d_rd_beat_q <= 0;
            i_rd_last_q <= 1'b1; d_rd_last_q <= 1'b1;
            i_rd_id_q <= 0; d_rd_id_q <= 0;
            i_rd_error_q <= 1'b0; d_rd_error_q <= 1'b0;
            i_rdata_q <= 32'b0; d_rdata_q <= 32'b0;
            d_aw_pending_q <= 1'b0; d_w_done_q <= 1'b0;
            d_write_active_q <= 1'b0; d_bvalid_q <= 1'b0;
            d_awaddr_q <= 0; d_awlen_q <= 0;
            d_awid_q <= 0; d_w_count_q <= 0; d_write_error_q <= 1'b0;
            d_bresp_q <= 2'b00; d_commit_idx_q <= 0;
            d_commit_addr_q <= 0;
            d_commit_read_q <= 1'b0; d_merge_old_q <= 32'b0;
            d_commit_write_q <= 1'b0; d_merged_word_q <= 32'b0;
        end else begin
            if (i_mem_re) i_rdata_q <= mem_i[i_mem_ra];
            if (d_mem_re) d_rdata_q <= mem_d[d_mem_ra];
            if (i_ar_hs) begin
                i_rd_active_q <= 1'b1;
                i_rd_addr_q <= i_araddr_i;
                i_rd_len_q <= i_arlen_i;
                i_rd_beat_q <= 0;
                i_rd_last_q <= (8'd0 == i_arlen_i);
                i_rd_id_q <= i_arid_i;
                i_rd_error_q <= !burst_ok(i_araddr_i,i_arlen_i,i_arsize_i,i_arburst_i);
                if (!burst_ok(i_araddr_i,i_arlen_i,i_arsize_i,i_arburst_i))
                    i_rdata_q <= 32'b0;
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
                if (!burst_ok(d_araddr_i,d_arlen_i,d_arsize_i,d_arburst_i))
                    d_rdata_q <= 32'b0;
            end else if (d_rd_active_q && d_rvalid_o && d_rready_i && d_rlast_o)
                d_rd_active_q <= 1'b0;
            else if (d_rd_active_q && d_rvalid_o && d_rready_i) begin
                d_rd_beat_q <= d_rd_beat_q + 1'b1;
                d_rd_last_q <= (d_rd_next_beat_w == d_rd_len_q);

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
            if (d_aw_pending_q && d_w_done_q && !d_write_active_q && !d_commit_read_q && !d_commit_write_q && !d_bvalid_q) begin
                d_bresp_q <= d_write_error_q ? 2'b11 : 2'b00;
                if (d_write_error_q)
                    d_bvalid_q <= 1'b1;
                else begin
                    d_commit_idx_q <= 0;
                    d_commit_addr_q <= d_awaddr_q >> 2;
                    d_commit_read_q <= 1'b1;
                end
            end

            // Read the old word through the synchronous D-side BRAM before
            // applying byte strobes.  This extra cycle keeps both replicated
            // memories in a strict 1R1W inference template.
            if (d_commit_read_q) begin
                d_merge_old_q <= mem_d[d_commit_addr_q];
                d_commit_read_q <= 1'b0;
                d_write_active_q <= 1'b1;
            end

            // Register the byte merge before driving the replicated RAMs.
            // This breaks the measured DRM -> merge -> distant DRM path.
            if (d_write_active_q) begin
                merged_word = d_merge_old_q;
                if (d_wstrb_q[d_commit_idx_q][0]) merged_word[7:0]   = d_wdata_q[d_commit_idx_q][7:0];
                if (d_wstrb_q[d_commit_idx_q][1]) merged_word[15:8]  = d_wdata_q[d_commit_idx_q][15:8];
                if (d_wstrb_q[d_commit_idx_q][2]) merged_word[23:16] = d_wdata_q[d_commit_idx_q][23:16];
                if (d_wstrb_q[d_commit_idx_q][3]) merged_word[31:24] = d_wdata_q[d_commit_idx_q][31:24];
                d_merged_word_q <= merged_word;
                d_commit_write_q <= 1'b1;
                d_write_active_q <= 1'b0;
            end

            // BVALID follows the actual write to both instruction/data copies.
            if (d_commit_write_q) begin
                mem_i[d_commit_addr_q] <= d_merged_word_q;
                mem_d[d_commit_addr_q] <= d_merged_word_q;
                d_commit_write_q <= 1'b0;
                if (d_commit_idx_q + 1'b1 >= d_w_count_q) begin
                    d_write_active_q <= 1'b0;
                    d_bvalid_q <= 1'b1;
                end else begin
                    d_commit_idx_q <= d_commit_idx_q + 1'b1;
                    d_commit_addr_q <= d_commit_addr_q + 1'b1;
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
