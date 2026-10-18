`timescale 1ns/1ps

// Fast end-to-end regression using a synthesizable-style AXI RAM instead of
// the vendor DDR PHY model:
// 32-bit video -> W0 packer -> DMA/uiFDMA -> AXI RAM -> R0 unpacker -> 32-bit.
module dma_axi_bram_tb;
    localparam integer XSIZE  = 64;
    localparam integer YSIZE  = 4;
    localparam integer PIXELS = XSIZE * YSIZE;

    reg core_clk = 1'b0;
    reg pix_clk  = 1'b0;
    reg rst_n    = 1'b0;
    always #5.000 core_clk = ~core_clk;   // 100 MHz AXI/UI clock
    always #6.734 pix_clk  = ~pix_clk;    // ~74.25 MHz video clock

    reg         w_en = 1'b0;
    reg         w_user = 1'b0;
    reg         w_valid = 1'b0;
    reg [31:0]  w_data = 32'd0;
    reg         w_last = 1'b0;
    wire        w_ready;
    wire [7:0]  w_sync;

    reg         r_en = 1'b0;
    reg         r_ready = 1'b1;
    wire        r_user;
    wire        r_valid;
    wire [31:0] r_data;
    wire        r_last;
    wire        r_vrst;
    wire [7:0]  r_sync;

    wire [7:0]   awid;
    wire [29:0]  awaddr;
    wire [7:0]   awlen;
    wire [2:0]   awsize;
    wire [1:0]   awburst;
    wire         awvalid;
    wire         awready;
    wire [255:0] wdata;
    wire [31:0]  wstrb;
    wire         wlast;
    wire         wvalid;
    wire         wready;
    wire [7:0]   bid;
    wire [1:0]   bresp;
    wire         bvalid;
    wire         bready;
    wire [7:0]   arid;
    wire [29:0]  araddr;
    wire [7:0]   arlen;
    wire [2:0]   arsize;
    wire [1:0]   arburst;
    wire         arvalid;
    wire         arready;
    wire [7:0]   rid;
    wire [255:0] rdata;
    wire [1:0]   rresp;
    wire         rlast;
    wire         axi_rvalid;
    wire         axi_rready;

    integer errors = 0;
    integer rx_count = 0;
    integer bubble_count = 0;
    reg     rx_started = 1'b0;

    function automatic [31:0] pixel_pattern(input integer n);
        begin
            pixel_pattern = {8'hA5, n[7:0], (n ^ 16'h5A3C)};
        end
    endfunction

    DMA4DDR_ctrl_v1 #(
        .AXI_DATA_WIDTH (256),
        .AXI_ADDR_WIDTH (32),
        .AXI_ID_WIDTH   (8),
        .ENABLE_VSYNC   (1),
        .ENABLE_W0      (1),
        .ENABLE_W1      (0),
        .ENABLE_W2      (0),
        .ENABLE_W3      (0),
        .ENABLE_R0      (1),
        .ENABLE_R1      (0),
        .ENABLE_R2      (0),
        .ENABLE_R3      (0),
        .ENABLE_R4      (0),
        .W0_BUFDEPTH    (2048),
        .W0_DATAWIDTH   (32),
        .W0_BASEADDR    (30'h0),
        .W0_XSIZE       (XSIZE),
        .W0_XSTRIDE     (XSIZE),
        .W0_YSIZE       (YSIZE),
        .W0_XDIV        (2),
        .W0_BUFSIZE     (3),
        .R0_BUFDEPTH    (2048),
        .R0_DATAWIDTH   (32),
        .R0_BASEADDR    (30'h0),
        .R0_XSIZE       (XSIZE),
        .R0_XSTRIDE     (XSIZE),
        .R0_YSIZE       (YSIZE),
        .R0_XDIV        (2),
        .R0_BUFSIZE     (3)
    ) u_dma (
        .I_ui_clk       (core_clk),
        .I_ui_rstn      (rst_n),
        .sys_rst_n      (rst_n),
        .M_AXI_ACLK     (core_clk),
        .M_AXI_ARESETn  (rst_n),

        .M_AXI_AWID     (awid),
        .M_AXI_AWADDR   (awaddr),
        .M_AXI_AWLEN    (awlen),
        .M_AXI_AWSIZE   (awsize),
        .M_AXI_AWBURST  (awburst),
        .M_AXI_AWVALID  (awvalid),
        .M_AXI_AWREADY  (awready),
        .M_AXI_WDATA    (wdata),
        .M_AXI_WSTRB    (wstrb),
        .M_AXI_WLAST    (wlast),
        .M_AXI_WVALID   (wvalid),
        .M_AXI_WREADY   (wready),
        .M_AXI_BID      (bid),
        .M_AXI_BRESP    (bresp),
        .M_AXI_BVALID   (bvalid),
        .M_AXI_BREADY   (bready),
        .M_AXI_ARID     (arid),
        .M_AXI_ARADDR   (araddr),
        .M_AXI_ARLEN    (arlen),
        .M_AXI_ARSIZE   (arsize),
        .M_AXI_ARBURST  (arburst),
        .M_AXI_ARVALID  (arvalid),
        .M_AXI_ARREADY  (arready),
        .M_AXI_RID      (rid),
        .M_AXI_RDATA    (rdata),
        .M_AXI_RRESP    (rresp),
        .M_AXI_RLAST    (rlast),
        .M_AXI_RVALID   (axi_rvalid),
        .M_AXI_RREADY   (axi_rready),

        .I_W0_en        (w_en),
        .I_W0_wclk      (pix_clk),
        .I_W0_tuser     (w_user),
        .I_W0_tvalid    (w_valid),
        .I_W0_tdata     (w_data),
        .I_W0_tlast     (w_last),
        .O_W0_tready    (w_ready),
        .O_W0_sync_cnt  (w_sync),
        .I_W0_buf       (8'd0),

        .I_R0_en        (r_en),
        .I_R0sync_en    (1'b1),
        .I_R0_rclk      (pix_clk),
        .I_R0_tready    (r_ready),
        .O_R0_tuser     (r_user),
        .O_R0_tvalid    (r_valid),
        .O_R0_tdata     (r_data),
        .O_R0_vrst      (r_vrst),
        .O_R0_tlast     (r_last),
        .O_R0_sync_cnt  (r_sync),
        .I_R0_buf       (8'd0)
    );

    axi_ram_256 #(.ADDR_WIDTH(30), .MEM_WORDS(4096)) u_ram (
        .clk      (core_clk),
        .resetn   (rst_n),
        .awid     (awid),
        .awaddr   (awaddr),
        .awlen    (awlen),
        .awsize   (awsize),
        .awburst  (awburst),
        .awvalid  (awvalid),
        .awready  (awready),
        .wdata    (wdata),
        .wstrb    (wstrb),
        .wlast    (wlast),
        .wvalid   (wvalid),
        .wready   (wready),
        .bid      (bid),
        .bresp    (bresp),
        .bvalid   (bvalid),
        .bready   (bready),
        .arid     (arid),
        .araddr   (araddr),
        .arlen    (arlen),
        .arsize   (arsize),
        .arburst  (arburst),
        .arvalid  (arvalid),
        .arready  (arready),
        .rid      (rid),
        .rdata    (rdata),
        .rresp    (rresp),
        .rlast    (rlast),
        .rvalid   (axi_rvalid),
        .rready   (axi_rready)
    );

    // Output scoreboard.  With ready continuously high, no valid gap is
    // permitted once the first pixel of the frame appears.
    always @(posedge pix_clk) begin
        if (!rst_n) begin
            rx_count     = 0;
            rx_started   = 1'b0;
            bubble_count = 0;
        end else if (r_valid && r_ready) begin
            if (!rx_started) begin
                rx_started = 1'b1;
                if (!r_user) begin
                    $display("ERROR: first R0 pixel did not carry tuser");
                    errors = errors + 1;
                end
            end
            if (r_data !== pixel_pattern(rx_count)) begin
                $display("ERROR @%0t: R0 pixel %0d exp=%08x got=%08x",
                         $time, rx_count, pixel_pattern(rx_count), r_data);
                errors = errors + 1;
            end
            if (r_last !== ((rx_count % XSIZE) == XSIZE-1)) begin
                $display("ERROR @%0t: tlast mismatch at pixel %0d", $time, rx_count);
                errors = errors + 1;
            end
            rx_count = rx_count + 1;
        end else if (rx_started && rx_count < PIXELS && r_ready) begin
            bubble_count = bubble_count + 1;
            $display("ERROR @%0t: R0 valid bubble after pixel %0d", $time, rx_count-1);
            errors = errors + 1;
        end
    end

    integer p;
    initial begin
        repeat (8) @(posedge core_clk);
        rst_n = 1'b1;
        repeat (20) @(posedge pix_clk);

        w_en = 1'b1;
        for (p = 0; p < PIXELS; p = p + 1) begin
            @(negedge pix_clk);
            w_valid = 1'b1;
            w_user  = (p == 0);
            w_last  = ((p % XSIZE) == XSIZE-1);
            w_data  = pixel_pattern(p);
        end
        @(negedge pix_clk);
        w_valid = 1'b0;
        w_user  = 1'b0;
        w_last  = 1'b0;
        w_data  = 32'd0;
        $display("[%0t] pushed %0d pixels into W0", $time, PIXELS);

        // Wait for the DMA to commit the complete frame, then generate the
        // frame-start pulse that RFIFO_VIDEO synchronizes into core_clk.
        wait (u_dma.O_w0_frame_done === 1'b1);
        $display("[%0t] W0 frame committed; requesting R0", $time);
        repeat (4) @(posedge pix_clk);
        @(negedge pix_clk); r_en = 1'b1;
        repeat (2) @(negedge pix_clk);
        r_en = 1'b0;

        wait (rx_count == PIXELS);
        repeat (5) @(posedge pix_clk);
        if (!r_last && rx_count != 0) begin
            // r_last is allowed to drop immediately after the accepted beat;
            // line-marker correctness is already checked beat-by-beat above.
        end

        $display("=================================================");
        $display("DMA_AXI_BRAM: pixels=%0d bubbles=%0d errors=%0d",
                 rx_count, bubble_count, errors);
        if (errors == 0 && bubble_count == 0)
            $display("DMA_AXI_BRAM_TB PASS");
        else
            $fatal(1, "DMA_AXI_BRAM_TB FAIL");
        $display("=================================================");
        $finish;
    end

    initial begin
        #2_000_000;
        $fatal(1, "DMA_AXI_BRAM_TB TIMEOUT: rx=%0d/%0d, W0_MS=%0d R0_MS=%0d",
               rx_count, PIXELS, u_dma.W0_MS, u_dma.R0_MS);
    end
endmodule


module axi_ram_256 #(
    parameter integer ADDR_WIDTH = 30,
    parameter integer MEM_WORDS  = 4096
)(
    input  wire                  clk,
    input  wire                  resetn,
    input  wire [7:0]            awid,
    input  wire [ADDR_WIDTH-1:0] awaddr,
    input  wire [7:0]            awlen,
    input  wire [2:0]            awsize,
    input  wire [1:0]            awburst,
    input  wire                  awvalid,
    output wire                  awready,
    input  wire [255:0]          wdata,
    input  wire [31:0]           wstrb,
    input  wire                  wlast,
    input  wire                  wvalid,
    output wire                  wready,
    output reg  [7:0]            bid,
    output wire [1:0]            bresp,
    output reg                   bvalid,
    input  wire                  bready,
    input  wire [7:0]            arid,
    input  wire [ADDR_WIDTH-1:0] araddr,
    input  wire [7:0]            arlen,
    input  wire [2:0]            arsize,
    input  wire [1:0]            arburst,
    input  wire                  arvalid,
    output wire                  arready,
    output reg  [7:0]            rid,
    output reg  [255:0]          rdata,
    output wire [1:0]            rresp,
    output reg                   rlast,
    output reg                   rvalid,
    input  wire                  rready
);
    reg [255:0] mem [0:MEM_WORDS-1];
    reg         wr_active;
    reg [ADDR_WIDTH-1:0] wr_addr;
    reg [7:0]   wr_left;
    reg [7:0]   wr_id;
    reg         rd_active;
    reg [ADDR_WIDTH-1:0] rd_addr;
    reg [7:0]   rd_left;
    reg [7:0]   rd_id;
    integer j;
    integer byte_index;

    assign awready = resetn && !wr_active && !bvalid;
    assign wready  = resetn && wr_active && !bvalid;
    assign bresp   = 2'b00;
    assign arready = resetn && !rd_active && !rvalid;
    assign rresp   = 2'b00;

    always @(posedge clk) begin
        if (!resetn) begin
            wr_active <= 1'b0;
            wr_addr   <= {ADDR_WIDTH{1'b0}};
            wr_left   <= 8'd0;
            wr_id     <= 8'd0;
            bid       <= 8'd0;
            bvalid    <= 1'b0;
            rd_active <= 1'b0;
            rd_addr   <= {ADDR_WIDTH{1'b0}};
            rd_left   <= 8'd0;
            rd_id     <= 8'd0;
            rid       <= 8'd0;
            rdata     <= 256'd0;
            rlast     <= 1'b0;
            rvalid    <= 1'b0;
        end else begin
            if (bvalid && bready)
                bvalid <= 1'b0;

            if (awvalid && awready) begin
                if (awsize != 3'd5 || awburst != 2'b01) begin
                    $display("ERROR: unsupported AXI write size/burst size=%0d burst=%0d", awsize, awburst);
                    $fatal(1);
                end
                wr_active <= 1'b1;
                wr_addr   <= awaddr;
                wr_left   <= awlen;
                wr_id     <= awid;
            end

            if (wvalid && wready) begin
                for (byte_index = 0; byte_index < 32; byte_index = byte_index + 1)
                    if (wstrb[byte_index])
                        mem[wr_addr[16:5]][byte_index*8 +: 8] <= wdata[byte_index*8 +: 8];
                if (wlast || wr_left == 0) begin
                    if (!wlast || wr_left != 0) begin
                        $display("ERROR: AXI WLAST/length mismatch left=%0d wlast=%b", wr_left, wlast);
                        $fatal(1);
                    end
                    wr_active <= 1'b0;
                    bid       <= wr_id;
                    bvalid    <= 1'b1;
                end else begin
                    wr_addr <= wr_addr + 30'd32;
                    wr_left <= wr_left - 1'b1;
                end
            end

            if (arvalid && arready) begin
                if (arsize != 3'd5 || arburst != 2'b01) begin
                    $display("ERROR: unsupported AXI read size/burst size=%0d burst=%0d", arsize, arburst);
                    $fatal(1);
                end
                rd_active <= 1'b1;
                rd_addr   <= araddr;
                rd_left   <= arlen;
                rd_id     <= arid;
            end

            if (rvalid && rready) begin
                rvalid <= 1'b0;
                if (rlast) begin
                    rd_active <= 1'b0;
                    rlast <= 1'b0;
                end else begin
                    rd_addr <= rd_addr + 30'd32;
                    rd_left <= rd_left - 1'b1;
                end
            end

            // Registered read response; a held RVALID is never overwritten.
            if (rd_active && !rvalid) begin
                rid    <= rd_id;
                rdata  <= mem[rd_addr[16:5]];
                rlast  <= (rd_left == 0);
                rvalid <= 1'b1;
            end
        end
    end
endmodule

