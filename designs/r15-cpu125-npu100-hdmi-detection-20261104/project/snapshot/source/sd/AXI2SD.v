// SPDX-License-Identifier: BSD-3-Clause
//
// AXI-Lite-like control wrapper for the native SD sector engine.
//
// The CPU-side interconnect has already restricted MMIO transactions to one
// aligned 32-bit beat.  This block therefore implements the same small
// AXI-Lite subset used by soc_uart_axi: independent AW/W capture, one B
// response, and one outstanding AR/R response.  AXI IDs and burst sidebands
// are deliberately handled by the outer SoC and do not enter this peripheral.
//
// The SD engine emits one byte on outen.  Four bytes are packed into a small
// word FIFO here, so a CPU can read a 512-byte sector as 128 32-bit loads.
// The FIFO is clocked by the SoC clock; sd_sectors_high generates sdclk as a
// divided output of the same clock.  There is no unsafe clock-domain crossing
// in this first integration.

module AXI2SD #(
    parameter integer CLK_FREQ_HZ = 125_000_000,
    parameter integer SD_DATA_CLK_HZ = 6_250_000,
    // Staged IO prototype. Defaults preserve the existing functional profile.
    parameter integer SD_IO_PIPELINE = 0,
    parameter integer SD_IO_RAW_NEGEDGE = 1,
    parameter integer SD_IO_DATA_EXTRA_CYCLES = 3,
    parameter integer SD_IO_CMD_EXTRA_CYCLES = 2,
    parameter integer INIT_PRECLOCKS = 64000,
    parameter integer HS_TIMEOUT_CYCLES = CLK_FREQ_HZ / 10,
    parameter integer FIFO_WORDS  = 1024
) (
    input  wire        clk,
    input  wire        resetn,

    input  wire [31:0] s_awaddr,
    input  wire        s_awvalid,
    output wire        s_awready,
    input  wire [31:0] s_wdata,
    input  wire [3:0]  s_wstrb,
    input  wire        s_wvalid,
    output wire        s_wready,
    output wire [1:0]  s_bresp,
    output wire        s_bvalid,
    input  wire        s_bready,

    input  wire [31:0] s_araddr,
    input  wire        s_arvalid,
    output wire        s_arready,
    output wire [31:0] s_rdata,
    output wire [1:0]  s_rresp,
    output wire        s_rvalid,
    input  wire        s_rready,

    output wire        sdclk,
    inout  wire        sdcmd,
    inout  wire [3:0]  sddat,

    output wire [3:0]  card_stat_o,
    output wire [1:0]  card_type_o,
    output wire        busy_o,
    output wire        done_o,
    output wire        error_o,

    // Optional hardware path: the same SD byte stream can be sent directly
    // to DMA4DDR_ctrl_v1/W2.  The CPU still controls the transfer through the
    // CSRs below; these ports carry only the resulting 32-bit AXIS stream.
    output wire [31:0] dma_addr_base_o,
    output wire [31:0] dma_filesize_o,
    output wire        dma_write_start_o,
    output wire        dma_tvalid_o,
    input  wire        dma_tready_i,
    output wire [31:0] dma_tdata_o,
    output wire [3:0]  dma_tstrb_o,
    input  wire        dma_done_i,
    // Sticky AXI BRESP error reported by DMA4DDR_ctrl_v1/W2.  A write
    // response is independent of the AXIS data handshake, so it must be
    // carried alongside the completion pulse rather than inferred from it.
    input  wire        dma_error_i
);

    localparam integer FIFO_PTR_W = (FIFO_WORDS <= 2) ? 1 : $clog2(FIFO_WORDS);

    // Register offsets relative to SOC_SD_BASE_ADDR (0x10001000).
    localparam [11:0] REG_CTRL       = 12'h000; // bit0 start, bit1 clear FIFO, bit2 clear status
    localparam [11:0] REG_SECTOR     = 12'h004; // LBA
    localparam [11:0] REG_COUNT      = 12'h008; // sectors, zero is treated as one
    localparam [11:0] REG_CARD_STAT  = 12'h00c;
    // DATA_STAT[3:2] keeps the native reader state. DATA_STAT[7:4] mirrors
    // the live DAT[3:0] input levels, which makes a board bring-up timeout
    // distinguish a missing data response from a FIFO error.
    localparam [11:0] REG_DATA_STAT  = 12'h010;
    // Diagnostic pin levels are sampled independently of the SD payload phase.
    // Two stages prevent asynchronous DAT pins from directly feeding the CPU
    // read-data register. This CSR reports per-pin levels, not an atomic token.
    (* PAP_ASYNC_REG = 1, syn_preserve = 1 *) reg [3:0] sd_diag_meta_q;
    (* PAP_ASYNC_REG = 1, syn_preserve = 1 *) reg [3:0] sd_diag_sync_q;
    always @(posedge clk or negedge resetn) begin
        if (!resetn) begin
            sd_diag_meta_q <= 4'hf;
            sd_diag_sync_q <= 4'hf;
        end else begin
            sd_diag_meta_q <= sddat;
            sd_diag_sync_q <= sd_diag_meta_q;
        end
    end
    localparam [11:0] REG_CARD_TYPE  = 12'h014;
    localparam [11:0] REG_FIFO_LEVEL = 12'h018; // 32-bit words available
    localparam [11:0] REG_FIFO_DATA  = 12'h01c; // pop one 32-bit word
    localparam [11:0] REG_STATUS     = 12'h020; // busy/done/error/overflow
    // Direct SD -> DDR command/status registers.  DMA_DEST is a CPU address
    // in the normal 0x8... DDR window; the hardware writer subtracts
    // 0x8000_0000 before presenting the local DMA address to W2.
    localparam [11:0] REG_DMA_DEST   = 12'h024;
    localparam [11:0] REG_DMA_STATUS = 12'h028; // bit0 mode, bit1 busy, bit2 done, bit3 error
    localparam [11:0] REG_HS_STATUS  = 12'h02c; // CMD6 error/selection/version/support/busy

    // sd_sectors_high has no downstream ready signal.  The packing FIFO is
    // therefore the only elasticity on the native SD stream.  A direct DMA
    // command is bounded to the number of complete sectors that fit in this
    // FIFO; the software driver splits larger requests into these chunks.
    localparam integer FIFO_SECTOR_CAPACITY = FIFO_WORDS / 128;

    reg [31:0] awaddr_r, wdata_r;
    reg [3:0]  wstrb_r;
    reg        aw_hold_r, w_hold_r, bvalid_r;
    reg [31:0] rdata_r;
    reg        rvalid_r;

    wire aw_fire = s_awvalid && s_awready;
    wire w_fire  = s_wvalid  && s_wready;
    wire wr_commit = !bvalid_r &&
                     (aw_hold_r || aw_fire) && (w_hold_r || w_fire);
    wire [31:0] wr_addr_now = aw_hold_r ? awaddr_r : s_awaddr;
    wire [31:0] wr_data_now = w_hold_r ? wdata_r : s_wdata;
    wire [3:0]  wr_strb_now = w_hold_r ? wstrb_r : s_wstrb;
    wire ar_fire = s_arvalid && s_arready;

    assign s_awready = !aw_hold_r && !bvalid_r;
    assign s_wready  = !w_hold_r  && !bvalid_r;
    assign s_bresp   = 2'b00;
    assign s_bvalid  = bvalid_r;
    assign s_arready = !rvalid_r && !bvalid_r;
    assign s_rdata   = rdata_r;
    assign s_rresp   = 2'b00;
    assign s_rvalid  = rvalid_r;

    reg [31:0] sector_q;
    reg [7:0]  count_q;
    reg [31:0] dma_dest_q;
    reg        start_pending_q;
    reg        rstart_pulse_q;
    reg        dma_mode_q;
    reg        dma_active_q;
    reg        sd_card_done_q;
    reg        dma_ddr_done_q;

    wire start_cmd = wr_commit && (wr_addr_now[11:0] == REG_CTRL) &&
                      wr_strb_now[0] && wr_data_now[0];
    wire dma_start_cmd = wr_commit && (wr_addr_now[11:0] == REG_CTRL) &&
                          wr_strb_now[0] && wr_data_now[3];
    wire clear_fifo_cmd = wr_commit && (wr_addr_now[11:0] == REG_CTRL) &&
                          wr_strb_now[0] && wr_data_now[1];
    wire clear_status_cmd = wr_commit && (wr_addr_now[11:0] == REG_CTRL) &&
                            wr_strb_now[0] && wr_data_now[2];

    wire [3:0] card_stat;
    wire [1:0] card_type;
    wire [1:0] data_stat;
    wire [31:0] hs_status;
    wire hs_init_error = (hs_status[3:0] != 0);
    wire       rbusy;
    wire       wait_to_read;
    wire       rsector_done;
    wire       sd_outen;
    wire [8:0] sd_outaddr;
    wire [7:0] sd_outbyte;

    // `sd_sectors_high` performs native SD initialization and CMD17/CMD18
    // reads.  Its protocol-facing signals are intentionally kept visible in
    // this wrapper so the CSR behavior remains easy to probe in simulation.
    sd_sectors_high #(
        .CLK_FREQ_HZ(CLK_FREQ_HZ), .SD_DATA_CLK_HZ(SD_DATA_CLK_HZ),
        .SD_IO_PIPELINE(SD_IO_PIPELINE), .SD_IO_RAW_NEGEDGE(SD_IO_RAW_NEGEDGE),
        .SD_IO_DATA_EXTRA_CYCLES(SD_IO_DATA_EXTRA_CYCLES),
        .SD_IO_CMD_EXTRA_CYCLES(SD_IO_CMD_EXTRA_CYCLES),
        .INIT_PRECLOCKS(INIT_PRECLOCKS), .HS_TIMEOUT_CYCLES(HS_TIMEOUT_CYCLES)
    ) u_sd_sectors_high (
        .rstn          (resetn),
        .clk           (clk),
        .sdclk         (sdclk),
        .sdcmd         (sdcmd),
        .sddat0        (sddat[0]),
        .sddat1        (sddat[1]),
        .sddat2        (sddat[2]),
        .sddat3        (sddat[3]),
        .card_stat     (card_stat),
        .card_type     (card_type),
        .data_stat     (data_stat),
        .hs_status_o   (hs_status),
        .rstart        (rstart_pulse_q),
        .rsector       (sector_q),
        .rsector_count (count_q),
        .rbusy         (rbusy),
        .wait_to_read  (wait_to_read),
        .rsector_done  (rsector_done),
        .outen         (sd_outen),
        .outaddr       (sd_outaddr),
        .outbyte       (sd_outbyte)
    );

    // FIFO/state declarations are placed before the AXI read process so the
    // file remains valid Verilog-2001 for both PDS and ModelSim compilers.
    reg [31:0] fifo_mem [0:FIFO_WORDS-1];
    reg [FIFO_PTR_W-1:0] fifo_wr_ptr, fifo_rd_ptr;
    reg [FIFO_PTR_W:0]   fifo_level /* synthesis syn_useenables = 0 */;
    reg [1:0]            pack_index;
    reg [31:0]           pack_word;
    reg                  fifo_overflow;
    reg                  done_sticky;
    reg                  error_sticky;
    reg                  sd_read_active_q;
    reg [7:0]            sectors_seen_q;

    // The direct-DMA writer reads the very same packed FIFO used by the
    // software FIFO interface.  A transfer selects one consumer at a time:
    // REG_FIFO_DATA is blocked while dma_mode_q is set, so a word can never be
    // removed twice.  Keeping one packing FIFO also guarantees that normal
    // CPU reads and DMA reads see identical little-endian word ordering.
    reg [31:0] fifo_ram_head_q;
    reg [31:0] fifo_forward_data_q;
    reg fifo_forward_q;
    wire [31:0] fifo_head_data = fifo_forward_q ? fifo_forward_data_q : fifo_ram_head_q;
    wire        dma_fifo_src_valid = (fifo_level != 0) && dma_mode_q;
    wire [31:0] dma_fifo_src_data  = (fifo_level != 0) ? fifo_head_data : 32'd0;
    wire        dma_fifo_pop;
    wire        dma_stream_busy;
    wire        dma_stream_done;
    wire        dma_stream_error;
    wire [31:0] dma_payload_words = {17'd0, count_q, 7'd0}; // count * 128 words

    sd_dma_axis_writer #(
        .CPU_DDR_BASE_ADDR(32'h8000_0000)
    ) u_sd_dma_axis_writer (
        .clk_i             (clk),
        .rst_i             (!resetn),
        .start_i           (rstart_pulse_q && dma_mode_q),
        .dst_addr_i        (dma_dest_q),
        .payload_words_i   (dma_payload_words),
        .src_valid_i       (dma_fifo_src_valid),
        .src_data_i        (dma_fifo_src_data),
        .src_pop_o         (dma_fifo_pop),
        .dma_addr_base_o   (dma_addr_base_o),
        .dma_filesize_o    (dma_filesize_o),
        .dma_write_start_o (dma_write_start_o),
        .dma_tvalid_o      (dma_tvalid_o),
        .dma_tready_i      (dma_tready_i),
        .dma_tdata_o       (dma_tdata_o),
        .dma_tstrb_o       (dma_tstrb_o),
        .busy_o            (dma_stream_busy),
        .stream_done_o     (dma_stream_done),
        .error_o           (dma_stream_error)
    );

    // sd_sectors_high's rbusy covers only initialization command states.
    // Track the requested transfer so software sees BUSY until its final
    // sector has completed.  sd_sectors_high pulses rsector_done once per
    // sector, so the wrapper counts those pulses before asserting DONE.
    wire sd_busy_status = rbusy || start_pending_q || rstart_pulse_q ||
                          sd_read_active_q || dma_active_q;
    wire sd_transfer_done = rsector_done &&
                            ((count_q == 8'd1) ||
                             (sectors_seen_q >= (count_q - 8'd1)));
    // native_ready is the native WAIT state (11), where rbusy is0.
    // For an unknown native state readiness is0/X and rbusy cannot be1,
    // so readiness also absorbs the initialization-busy term in four-state
    // logic. Keep the public full BUSY expression above unchanged.
    wire sd_transfer_busy_w = start_pending_q || rstart_pulse_q ||
                              sd_read_active_q || dma_active_q;
    wire transfer_count_valid_w = (FIFO_SECTOR_CAPACITY >= 1) &&
                                  (count_q <= FIFO_SECTOR_CAPACITY);
    // sd_sectors_high exposes WAIT only after CMD0..CMD16 initialization has
    // completed.  Do not accept a command while the native engine is still
    // recovering from reset or a previous protocol error; it has no command
    // queue and would otherwise leave the wrapper believing a read started.
    wire native_ready_w = wait_to_read;
    wire start_count_invalid_w = (start_cmd || dma_start_cmd) &&
                                 !sd_transfer_busy_w && native_ready_w &&
                                 !transfer_count_valid_w;
    wire start_accept_w = (start_cmd || dma_start_cmd) &&
                          !sd_transfer_busy_w && native_ready_w &&
                          transfer_count_valid_w;
    // A fault must release BUSY so software can observe the error and recover.
    // `fifo_overflow` and the native data error are sticky until software clears
    // status/FIFO; the DMA writer's error is only relevant while a DMA command
    // is active (it clears itself on the next valid start).
    // dma_error_i is a completion-qualified pulse from DMA4DDR_ctrl_v1.  The
    // underlying uiFDMA latch intentionally survives until its next physical
    // request, so sampling it during the SD read phase would carry an old
    // BRESP error into a new command.  The local stream writer error remains
    // immediate because it belongs to this wrapper transaction.
    wire dma_fault_w = hs_init_error || (data_stat == 2'd3) || fifo_overflow ||
                       (dma_mode_q && (dma_stream_error ||
                                       (dma_done_i && dma_error_i)));

    // Control registers and AXI response holding registers.
    always @(posedge clk or negedge resetn) begin
        if (!resetn) begin
            awaddr_r       <= 32'd0;
            wdata_r        <= 32'd0;
            wstrb_r        <= 4'd0;
            aw_hold_r      <= 1'b0;
            w_hold_r       <= 1'b0;
            bvalid_r       <= 1'b0;
            rdata_r        <= 32'd0;
            rvalid_r       <= 1'b0;
            sector_q       <= 32'd0;
            count_q        <= 8'd1;
            dma_dest_q     <= 32'h9000_0000;
        end else begin
            if (aw_fire) begin
                awaddr_r  <= s_awaddr;
                aw_hold_r <= 1'b1;
            end
            if (w_fire) begin
                wdata_r   <= s_wdata;
                wstrb_r   <= s_wstrb;
                w_hold_r  <= 1'b1;
            end

            if (wr_commit) begin
                aw_hold_r <= 1'b0;
                w_hold_r  <= 1'b0;
                bvalid_r  <= 1'b1;
                case (wr_addr_now[11:0])
                    REG_SECTOR:
                        if (wr_strb_now[0]) sector_q <= wr_data_now;
                    REG_COUNT:
                        if (wr_strb_now[0])
                            count_q <= (wr_data_now[7:0] == 8'd0) ? 8'd1 : wr_data_now[7:0];
                    REG_DMA_DEST:
                        if (wr_strb_now[0]) dma_dest_q <= wr_data_now;
                    default: begin end
                endcase
            end else if (bvalid_r && s_bready) begin
                bvalid_r <= 1'b0;
            end

            if (ar_fire) begin
                case (s_araddr[11:0])
                    REG_CTRL:       rdata_r <= {31'd0, start_pending_q};
                    REG_SECTOR:     rdata_r <= sector_q;
                    REG_COUNT:      rdata_r <= {24'd0, count_q};
                    REG_CARD_STAT:  rdata_r <= {28'd0, card_stat};
                    REG_DATA_STAT:  rdata_r <= {24'd0, sd_diag_sync_q, data_stat, 2'd0};
                    REG_CARD_TYPE:  rdata_r <= {30'd0, card_type};
                    REG_FIFO_LEVEL: rdata_r <= {{(32-(FIFO_PTR_W+1)){1'b0}}, fifo_level};
                    REG_FIFO_DATA:  rdata_r <= (!dma_mode_q && (fifo_level != 0)) ? fifo_head_data : 32'd0;
                    REG_STATUS:     rdata_r <= {27'd0, fifo_overflow, error_sticky, done_sticky, sd_busy_status, wait_to_read};
                    REG_DMA_DEST:   rdata_r <= dma_dest_q;
                    REG_DMA_STATUS: rdata_r <= {28'd0, error_sticky, done_sticky, dma_active_q, dma_mode_q};
                    REG_HS_STATUS:  rdata_r <= hs_status;
                    default:        rdata_r <= 32'd0;
                endcase
                rvalid_r <= 1'b1;
            end else if (rvalid_r && s_rready) begin
                rvalid_r <= 1'b0;
            end
        end
    end

    // A start is accepted only when the card is in its ready/wait state.  The
    // software driver polls STATUS.WAIT before issuing the command; rejecting
    // an early write avoids pretending that a request was queued while the
    // native CMD0..CMD16 initialization sequence is still running.
    always @(posedge clk or negedge resetn) begin
        if (!resetn) begin
            start_pending_q <= 1'b0;
            rstart_pulse_q  <= 1'b0;
            sd_read_active_q <= 1'b0;
            dma_mode_q      <= 1'b0;
            dma_active_q    <= 1'b0;
            sd_card_done_q  <= 1'b0;
            dma_ddr_done_q  <= 1'b0;
        end else begin
            rstart_pulse_q <= 1'b0;
            if (start_accept_w) begin
                start_pending_q <= 1'b1;
                dma_mode_q      <= dma_start_cmd;
                dma_active_q    <= dma_start_cmd;
                sd_card_done_q  <= 1'b0;
                dma_ddr_done_q  <= 1'b0;
            end
            if (start_pending_q && wait_to_read && !rbusy) begin
                rstart_pulse_q  <= 1'b1;
                start_pending_q <= 1'b0;
                sd_read_active_q <= 1'b1;
            end
            if (sd_transfer_done)
                sd_read_active_q <= 1'b0;

            // The card and DDR sides complete independently.  Keeping both
            // latches avoids a one-cycle ordering dependency between the
            // final SD sector pulse and W2's delayed AXI B response.
            if (dma_mode_q && sd_transfer_done)
                sd_card_done_q <= 1'b1;
            if (dma_mode_q && dma_done_i && !dma_error_i)
                dma_ddr_done_q <= 1'b1;
            if (dma_mode_q &&
                (sd_card_done_q || sd_transfer_done) &&
                (dma_ddr_done_q || (dma_done_i && !dma_error_i))) begin
                dma_active_q   <= 1'b0;
                dma_mode_q     <= 1'b0;
                sd_card_done_q <= 1'b0;
                dma_ddr_done_q <= 1'b0;
            end

            // Native SD errors, FIFO overflow and an invalid DMA destination
            // must terminate the active operation.  Without this release a
            // failed transfer would leave STATUS.BUSY and DMA_STATUS.BUSY set
            // forever, making a board-level recovery impossible.
            if (dma_fault_w) begin
                start_pending_q  <= 1'b0;
                rstart_pulse_q   <= 1'b0;
                sd_read_active_q <= 1'b0;
                if (dma_mode_q) begin
                    dma_active_q   <= 1'b0;
                    dma_mode_q     <= 1'b0;
                    sd_card_done_q <= 1'b0;
                    dma_ddr_done_q <= 1'b0;
                end
            end
        end
    end

    // Four byte SD stream beats are packed into a 32-bit synchronous FIFO.
    // The depth covers eight sectors and gives software enough time to drain
    // the FIFO while the card continues its read burst.
    wire fifo_cpu_pop = ar_fire && (s_araddr[11:0] == REG_FIFO_DATA) &&
                        !dma_mode_q && (fifo_level != 0);
    wire fifo_pop = fifo_cpu_pop || dma_fifo_pop;
    wire fifo_push = sd_outen && (pack_index == 2'd3);
    // A simultaneous pop frees a slot at the same clock edge.  Treating a
    // full FIFO as unconditionally full would raise a false overflow and drop
    // the incoming word exactly when the DMA consumer is making progress.
    wire fifo_push_accept = fifo_push &&
                            ((fifo_level < FIFO_WORDS) || fifo_pop);

    // Synchronous read-ahead: at this edge capture the head that will be
    // visible AFTER the accepted pop. New sole-word writes are forwarded,
    // avoiding dependence on the physical RAM read-during-write mode.
    wire [FIFO_PTR_W-1:0] fifo_rd_next = (fifo_rd_ptr == FIFO_WORDS-1) ?
        {FIFO_PTR_W{1'b0}} : fifo_rd_ptr + 1'b1;
    wire [FIFO_PTR_W-1:0] fifo_prefetch_addr = fifo_pop ? fifo_rd_next : fifo_rd_ptr;
    always @(posedge clk) begin
        fifo_ram_head_q <= fifo_mem[fifo_prefetch_addr];
        if (fifo_push_accept)
            fifo_forward_data_q <= {sd_outbyte, pack_word[23:0]};
    end
    always @(posedge clk or negedge resetn) begin
        if (!resetn) fifo_forward_q <= 1'b0;
        else if (clear_fifo_cmd || (dma_start_cmd && start_accept_w))
            fifo_forward_q <= 1'b0;
        else fifo_forward_q <= fifo_push_accept &&
            ((fifo_level == 0) || ((fifo_level == 1) && fifo_pop));
    end

    // Reset/clear invalidate queue state at this edge. An array write
    // to an invalidated slot is harmless: the next accepted push overwrites
    // each slot before it becomes valid. Keep full-queue protection so a
    // rejected push never overwrites a still-valid word.
    always @(posedge clk) begin
        if (fifo_push) begin
            if (fifo_push_accept)
                fifo_mem[fifo_wr_ptr] <= {sd_outbyte, pack_word[23:0]};
        end
    end

    always @(posedge clk or negedge resetn) begin
        if (!resetn) begin
            fifo_wr_ptr   <= {FIFO_PTR_W{1'b0}};
            fifo_rd_ptr   <= {FIFO_PTR_W{1'b0}};
            fifo_level    <= {(FIFO_PTR_W+1){1'b0}};
            pack_index    <= 2'd0;
            pack_word     <= 32'd0;
            fifo_overflow <= 1'b0;
        end else if (clear_fifo_cmd || (dma_start_cmd && start_accept_w)) begin
            fifo_wr_ptr   <= {FIFO_PTR_W{1'b0}};
            fifo_rd_ptr   <= {FIFO_PTR_W{1'b0}};
            fifo_level    <= {(FIFO_PTR_W+1){1'b0}};
            pack_index    <= 2'd0;
            pack_word     <= 32'd0;
            fifo_overflow <= 1'b0;
        end else begin
            if (sd_outen) begin
                case (pack_index)
                    2'd0: begin pack_word[7:0]   <= sd_outbyte; pack_index <= 2'd1; end
                    2'd1: begin pack_word[15:8]  <= sd_outbyte; pack_index <= 2'd2; end
                    2'd2: begin pack_word[23:16] <= sd_outbyte; pack_index <= 2'd3; end
                    default: begin
                        pack_word[31:24] <= sd_outbyte;
                        pack_index       <= 2'd0;
                    end
                endcase
            end

            if (fifo_push) begin
                if (fifo_push_accept) begin
                    if (fifo_wr_ptr == FIFO_WORDS-1)
                        fifo_wr_ptr <= {FIFO_PTR_W{1'b0}};
                    else
                        fifo_wr_ptr <= fifo_wr_ptr + 1'b1;
                end else begin
                    fifo_overflow <= 1'b1;
                end
            end
            if (fifo_pop) begin
                if (fifo_rd_ptr == FIFO_WORDS-1)
                    fifo_rd_ptr <= {FIFO_PTR_W{1'b0}};
                else
                    fifo_rd_ptr <= fifo_rd_ptr + 1'b1;
            end

            case ({fifo_push_accept, fifo_pop})
                2'b10: fifo_level <= fifo_level + 1'b1;
                2'b01: fifo_level <= fifo_level - 1'b1;
                default: begin end
            endcase
            if (clear_status_cmd)
                fifo_overflow <= 1'b0;
        end
    end

    always @(posedge clk or negedge resetn) begin
        if (!resetn) begin
            done_sticky  <= 1'b0;
            error_sticky <= 1'b0;
            sectors_seen_q <= 8'd0;
        end else begin
            if (start_accept_w || start_count_invalid_w || clear_status_cmd) begin
                done_sticky <= 1'b0;
                sectors_seen_q <= 8'd0;
            end
            if (clear_status_cmd)
                error_sticky <= 1'b0;
            if (rsector_done) begin
                if (sd_transfer_done && !dma_mode_q) begin
                    done_sticky <= 1'b1;
                    sectors_seen_q <= 8'd0;
                end else begin
                    sectors_seen_q <= sectors_seen_q + 8'd1;
                end
            end
            if (dma_mode_q &&
                (sd_card_done_q || sd_transfer_done) &&
                (dma_ddr_done_q || (dma_done_i && !dma_error_i))) begin
                done_sticky <= 1'b1;
                sectors_seen_q <= 8'd0;
            end
            if (hs_init_error || (data_stat == 2'd3) || fifo_overflow ||
                dma_stream_error || (dma_done_i && dma_error_i) ||
                start_count_invalid_w)
                error_sticky <= 1'b1;
        end
    end

    assign card_stat_o = card_stat;
    assign card_type_o = card_type;
    assign busy_o      = sd_busy_status;
    assign done_o      = done_sticky;
    assign error_o     = error_sticky;

endmodule
