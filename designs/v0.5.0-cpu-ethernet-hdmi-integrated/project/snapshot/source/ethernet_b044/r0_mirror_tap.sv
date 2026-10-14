//------------------------------------------------------------------------------
// r0_mirror_tap.sv
//
// Accepted-R0 read-only tap for the FPGA-to-PC video mirror.
//
// HDMI remains the sole owner of r0_tready.  This module observes only
// r0_tvalid && r0_tready, selects each new actual-R0 descriptor generation,
// and crosses
// the selected stream to the 125-MHz Ethernet domain through an asynchronous
// block-RAM FIFO.  FIFO overflow drops the current mirror frame; it never
// backpressures or interrupts HDMI.
//------------------------------------------------------------------------------
`timescale 1ns / 1ps

module r0_mirror_tap #(
    parameter integer H_ACTIVE       = 1280,
    parameter integer V_ACTIVE       = 720,
    parameter integer FIFO_ADDR_WIDTH = 13,
    parameter integer USE_FRAME_SEQUENCE = 0,
    parameter integer USE_PHY_READY = 0
)(
    input  wire        pix_clk,
    input  wire        pix_rst_n,
    input  wire        tx_clk,
    input  wire        tx_rst_n,
    input  wire        phy_ready,

    input  wire        r0_tvalid,
    input  wire        r0_tready,
    input  wire        r0_tuser,
    input  wire        r0_tlast,
    input  wire [31:0] r0_tdata,
    input  wire [31:0] r0_frame_sequence,
    input  wire        r0_frame_sequence_valid,

    output wire        tx_tvalid,
    input  wire        tx_tready,
    output wire        tx_tuser,
    output wire        tx_tlast,
    output wire [31:0] tx_tdata, // {16'd0, RGB565}; quantized once in this tap

    output reg  [31:0] accepted_pixel_count,
    output reg  [31:0] accepted_frame_count,
    output reg  [31:0] selected_complete_count,
    output reg  [31:0] dropped_frame_count,
    output reg  [31:0] overflow_count,
    output reg  [31:0] fifo_high_water
);

    localparam integer FIFO_WIDTH = 18;
    wire fifo_empty;
    // The FIFO write side is deliberately independent of HDMI flow control.
    // A selected frame is either accepted completely or marked dropped.
    reg select_this_frame;
    reg selected_active;
    reg selected_dropped;
    reg drop_counted;
    reg last_selected_sequence_valid;
    reg [31:0] last_selected_sequence, active_sequence;
    // PHY status is produced in TX/ref clock, not pixel clock. A slow
    // MDIO status transition crosses through two scalar synchronizer stages.
    // No PHY control or reset is driven back into HDMI/DDR.
    (* ASYNC_REG = "TRUE" *) reg [1:0] phy_ready_sync;
    always @(posedge pix_clk or negedge pix_rst_n) begin
        if (!pix_rst_n) phy_ready_sync <= 2'b00;
        else phy_ready_sync <= {phy_ready_sync[0], phy_ready};
    end
    wire link_live = USE_PHY_READY != 0 ? phy_ready_sync[1] : 1'b1;
    wire choose_frame = link_live && (USE_FRAME_SEQUENCE != 0 ?
        (r0_frame_sequence_valid && (!last_selected_sequence_valid ||
                                    r0_frame_sequence != last_selected_sequence)) : select_this_frame);

    // A two-word TX-clock prefetch queue isolates the large asynchronous
    // FIFO's read address from the packetizer's falling-edge tx_active state.
    // FIFO read enable is a function of rising-edge state only, so its BRAM
    // address/decode has a full TX cycle. Downstream ready affects only the
    // small queue, never HDMI ready or the async FIFO's same-cycle read address.
    reg [FIFO_WIDTH-1:0] tx_queue [0:1];
    reg tx_queue_wrptr, tx_queue_rdptr;
    reg [1:0] tx_queue_used;
    // sfifo is show-ahead, but its inferred block-RAM output has a registered
    // read path.  After an empty-to-nonempty transition, two complete
    // TX-clock edges are needed before fifo_dout is the new first word.  A
    // one-edge guard is insufficient in hardware and produces a one-pixel
    // circular rotation at the start of every selected frame.  The guard is
    // local to the TX-side prefetch and never feeds back to HDMI/R0 ready.
    reg [1:0] fifo_start_wait;
    (* ASYNC_REG = "TRUE" *) reg [1:0] tx_stage_rst_sync;
    wire tx_stage_rst = tx_stage_rst_sync[1];
    wire fifo_pull = !tx_stage_rst && !fifo_empty && (tx_queue_used < 2) &&
                     (fifo_start_wait == 2'd0);
    wire tx_pop = tx_tvalid && tx_tready;
    wire [FIFO_WIDTH-1:0] tx_head = tx_queue[tx_queue_rdptr];

    reg [15:0] source_line_count;
    wire fifo_rst = (!pix_rst_n) || (!tx_rst_n);
    wire r0_fire = r0_tvalid && r0_tready;
    wire [15:0] r0_rgb565 = {r0_tdata[23:19], r0_tdata[15:10], r0_tdata[7:3]};
    // RFIFO_VIDEO asserts R0 tlast at the final pixel of every line. Convert
    // the last line marker into the frame marker needed by the mirror.
    wire source_frame_last = r0_tlast && (source_line_count == V_ACTIVE-1);
    wire fifo_full;
    wire [FIFO_WIDTH-1:0] fifo_dout;
    wire [FIFO_ADDR_WIDTH-1:0] fifo_wrused;
    wire [FIFO_ADDR_WIDTH-1:0] fifo_rdused;
    wire fifo_wr_en = r0_fire && link_live &&
                       ((r0_tuser && choose_frame && !fifo_full) ||
                        (!r0_tuser && selected_active && !selected_dropped && !fifo_full));
    wire [FIFO_WIDTH-1:0] fifo_wr_data = {source_frame_last, r0_tuser, r0_rgb565};

    sfifo #(
        .DATA_WIDTH_W    (FIFO_WIDTH),
        .DATA_WIDTH_R    (FIFO_WIDTH),
        .ADDR_WIDTH_W    (FIFO_ADDR_WIDTH),
        .ADDR_WIDTH_R    (FIFO_ADDR_WIDTH),
        .AL_FULL_NUM     (4),
        .AL_EMPTY_NUM    (0),
        .SHOW_AHEAD_EN   (1),
        .OUTREG_EN       ("NOREG")
    ) u_r0_mirror_fifo (
        .rst        (fifo_rst),
        .clkw       (pix_clk),
        .we         (fifo_wr_en),
        .di         (fifo_wr_data),
        .full_flag  (fifo_full),
        .afull      (),
        .clkr       (tx_clk),
        .re         (fifo_pull),
        .dout       (fifo_dout),
        .empty_flag (fifo_empty),
        .rdusedw    (fifo_rdused),
        .wrusedw    (fifo_wrused)
    );

    assign tx_tvalid = !tx_stage_rst && (tx_queue_used != 0);
    assign tx_tlast  = tx_head[17];
    assign tx_tuser  = tx_head[16];
    assign tx_tdata  = {16'd0, tx_head[15:0]};

    always @(posedge tx_clk or posedge fifo_rst) begin
        if (fifo_rst)
            tx_stage_rst_sync <= 2'b11;
        else
            tx_stage_rst_sync <= {tx_stage_rst_sync[0], 1'b0};
    end

    always @(posedge tx_clk or posedge tx_stage_rst) begin
        if (tx_stage_rst) begin
            tx_queue_wrptr <= 1'b0;
            tx_queue_rdptr <= 1'b0;
            tx_queue_used  <= 2'd0;
            fifo_start_wait <= 2'd2;
        end else begin
            if ((tx_queue_used == 0) && fifo_empty)
                fifo_start_wait <= 2'd2;
            else if (fifo_start_wait != 2'd0)
                fifo_start_wait <= fifo_start_wait - 1'b1;
            if (fifo_pull) begin
                tx_queue[tx_queue_wrptr] <= fifo_dout;
                tx_queue_wrptr <= !tx_queue_wrptr;
            end
            if (tx_pop)
                tx_queue_rdptr <= !tx_queue_rdptr;
            case ({fifo_pull, tx_pop})
                2'b10: tx_queue_used <= tx_queue_used + 1'b1;
                2'b01: tx_queue_used <= tx_queue_used - 1'b1;
                default: ;
            endcase
        end
    end

    always @(posedge pix_clk or negedge pix_rst_n) begin
        if (!pix_rst_n) begin
            select_this_frame        <= 1'b1;
            last_selected_sequence_valid <= 1'b0;
            last_selected_sequence <= 32'd0;
            active_sequence <= 32'd0;
            selected_active           <= 1'b0;
            selected_dropped          <= 1'b0;
            drop_counted              <= 1'b0;
            source_line_count         <= 16'd0;
            accepted_pixel_count      <= 32'd0;
            accepted_frame_count      <= 32'd0;
            selected_complete_count   <= 32'd0;
            dropped_frame_count       <= 32'd0;
            overflow_count            <= 32'd0;
            fifo_high_water           <= 32'd0;
        end else begin
            // A selected-but-unsent generation must be eligible after
            // link restart, even if it completed at the tap before TX abort.
            // Do not collect repeated stale generations while link is down.
            if (!link_live) begin
                last_selected_sequence_valid <= 1'b0;
                if (selected_active && !selected_dropped && !drop_counted) begin
                    selected_dropped <= 1'b1;
                    drop_counted <= 1'b1;
                    dropped_frame_count <= dropped_frame_count + 1'b1;
                end
            end
            if (fifo_wrused > fifo_high_water)
                fifo_high_water <= fifo_wrused;

            if (r0_fire) begin
                if (source_frame_last)
                    source_line_count <= 16'd0;
                else if (r0_tlast)
                    source_line_count <= source_line_count + 1'b1;
                if (r0_tuser)
                    source_line_count <= 16'd0;

                accepted_pixel_count <= accepted_pixel_count + 1'b1;

                if (r0_tuser) begin
                    accepted_frame_count <= accepted_frame_count + 1'b1;

                    // A new frame marker is also the recovery point after a
                    // dropped/incomplete selected frame. In production, use
                    // the read descriptor, NOT the latest W0 counter. A
                    // failed capture remains eligible for retry. Alternate
                    // selection is retained only for legacy regression mode.
                    active_sequence <= r0_frame_sequence;
                    if (choose_frame) begin
                        selected_active  <= 1'b1;
                        selected_dropped <= fifo_full;
                        drop_counted     <= fifo_full;
                        if (fifo_full) begin
                            dropped_frame_count <= dropped_frame_count + 1'b1;
                            overflow_count      <= overflow_count + 1'b1;
                        end
                        if (source_frame_last) begin
                            selected_active <= 1'b0;
                            if (!fifo_full) begin
                                selected_complete_count <= selected_complete_count + 1'b1;
                                last_selected_sequence_valid <= 1'b1;
                                last_selected_sequence <= r0_frame_sequence;
                            end
                        end
                    end else begin
                        selected_active  <= 1'b0;
                        selected_dropped <= 1'b0;
                        drop_counted     <= 1'b0;
                    end
                    select_this_frame <= ~select_this_frame;
                end else if (selected_active) begin
                    if (!selected_dropped && link_live) begin
                        if (fifo_full) begin
                            selected_dropped <= 1'b1;
                            if (!drop_counted) begin
                                drop_counted       <= 1'b1;
                                dropped_frame_count <= dropped_frame_count + 1'b1;
                                overflow_count      <= overflow_count + 1'b1;
                            end
                        end
                    end

                    if (source_frame_last) begin
                        if (!selected_dropped && !fifo_full && link_live) begin
                            selected_complete_count <= selected_complete_count + 1'b1;
                            last_selected_sequence_valid <= 1'b1;
                            last_selected_sequence <= active_sequence;
                        end
                        selected_active <= 1'b0;
                    end
                end
            end
        end
    end
endmodule
