//----------------------------------------------------------------------------
// colorbar2hdmi_ddr_test.sv
//
// Project top level: colorbar -> DDR3 -> HDMI.
//
// STEP 1 (this file): get the DDR3 interface up.
//   Only the official HMIC_S IP is instantiated here. The AXI4 write/read
//   channels are brought out as internal nets and parked idle, so the colourbar
//   generator and HDMI readout can be wired in next without touching the DDR
//   side again.
//
// The IP instantiation below is deliberately a copy of the one in
// ddr3_bist/rtl/ddr3_bist_top.sv, which is proven to train: PLL locks, CPD
// locks, ddr_init_done asserts at ~154.9us in simulation. In particular the
// debug/calibration INPUTS are all driven -- leaving any of them floating makes
// the PHY come up with X on its reset/calibration controls and training never
// completes, while PLL and CPD still lock and make it look like a timing
// problem.
//
// Board clocking (from the vendor .fdc for this board):
//   sys_clk  D18  27 MHz   LVCMOS33
//   clk_p    N3   125 MHz  HSTL15D_I   } DDR reference clock, differential
//   clk_n    N2   125 MHz  HSTL15D_I   }
//   rst_in   C22           LVCMOS33
//
// NOTE ON CONSTRAINTS: the vendor's create_generated_clock lines reach into the
// IP by instance path, e.g. {u_ddr3_test_h.u_ddrphy_top.rst_clk_gpll/clkout0}.
// The instance here is named u_ddr3_ip, so those paths must be renamed to match
// when the .fdc is adapted from the 4_10 reference project.
//----------------------------------------------------------------------------
`timescale 1ns / 1ps

module colorbar2hdmi_ddr_test #(
    // DDR3 geometry -- must match the generated IP (see ipcore/ddr3_bist/para.vh)
    parameter integer MEM_ROW_WIDTH    = 15,
    parameter integer MEM_COLUMN_WIDTH = 10,
    parameter integer MEM_BANK_WIDTH   = 3,
    parameter integer MEM_DQ_WIDTH     = 32,
    parameter integer MEM_DQS_WIDTH    = 4,
    parameter integer CTRL_ADDR_WIDTH  = MEM_ROW_WIDTH + MEM_COLUMN_WIDTH + MEM_BANK_WIDTH,
    parameter integer AXI_ADDR_SHIFT   = 2,
    parameter integer AXI_ADDR_WIDTH   = CTRL_ADDR_WIDTH + AXI_ADDR_SHIFT,
    parameter integer AXI_DATA_WIDTH   = 8*MEM_DQ_WIDTH,
    parameter integer AXI_ID_WIDTH     = 8,
    parameter integer DEVICE_ID        = 0,
    // Active video geometry -- 720p60. Must match the DDR frame buffer.
    parameter integer H_ACTIVE         = 1280,
    parameter integer V_ACTIVE         = 720,
    // How long to wait for DDR init before flagging an error, in sys_clk cycles.
    // PHY training takes ~155us; at 27MHz that is ~4200 cycles, so 27MHz/1MHz
    // scale is generous. Default ~100ms worth of 27MHz cycles.
    parameter integer INIT_WDOG_CYCLES = 27_000_000/10
)(
    // ---- board clocks and reset ----------------------------------------
    input  wire                       sys_clk,        // D18, 27 MHz
    input  wire                       clk_p,          // N3, 125 MHz, HSTL15D_I
    input  wire                       clk_n,          // N2, 125 MHz, HSTL15D_I
    input  wire                       rst_in,         // C22 / KEY0, active low

    // ---- video timing + RGB out to the HDMI transmitter -----------------
    output wire                       pixclk_out,     // 74.25 MHz pixel clock
    output wire                       vs_out,
    output wire                       hs_out,
    output wire                       de_out,
    output wire [7:0]                 r_out,
    output wire [7:0]                 g_out,
    output wire [7:0]                 b_out,

    // ---- HDMI transmitter I2C init --------------------------------------
    output wire                       rstn_out,
    output wire                       hd_scl,
    inout  wire                       hd_sda,

    // ---- status LEDs, 8 on this board (led[0] = A20, ..., led[7] = B17) --
    // Bring-up observability. Without these the DDR status outputs would be
    // unconstrained, and a board that fails to train would look identical to
    // one that trained and is displaying nothing.
    //   led[0] HDMI I2C init done        led[4] ddrphy_cpd_lock
    //   led[1] ddr_init_done             led[5] frame heartbeat (toggles per frame)
    //   led[2] ddr_error (init never finished)   led[6] R0 stream active
    //   led[3] pll_lock                  led[7] reserved, tied 0
    output wire [7:0]                 led,

    // ---- DDR3 device pins ----------------------------------------------
    output wire                       mem_rst_n,
    output wire                       mem_ck,
    output wire                       mem_ck_n,
    output wire                       mem_cke,
    output wire                       mem_cs_n,
    output wire                       mem_ras_n,
    output wire                       mem_cas_n,
    output wire                       mem_we_n,
    output wire                       mem_odt,
    output wire [MEM_ROW_WIDTH-1:0]   mem_a,
    output wire [MEM_BANK_WIDTH-1:0]  mem_ba,
    inout  wire [MEM_DQ_WIDTH-1:0]    mem_dq,
    inout  wire [MEM_DQS_WIDTH-1:0]   mem_dqs,
    inout  wire [MEM_DQS_WIDTH-1:0]   mem_dqs_n,
    output wire [MEM_DQS_WIDTH-1:0]   mem_dm

    // NOTE: the DDR status signals (ddr_init_done / pll_lock / ddrphy_cpd_lock /
    // ddr_error) are deliberately NOT top-level ports. On a board build an
    // unconstrained output is either an error or gets auto-placed somewhere
    // meaningless, and all four are already visible on the status LEDs
    // (led[1..4]). For simulation they remain reachable by hierarchical
    // reference, e.g. u_dut.ddr_init_done.
);

    //------------------------------------------------------------------------
    // Reference clock: the board supplies it differentially (HSTL15D_I).
    //------------------------------------------------------------------------
    wire ref_clk;

    GTP_INBUFDS u_refclk_inbuf (
        .O  (ref_clk),
        .I  (clk_p),
        .IB (clk_n)
    );

    //------------------------------------------------------------------------
    // core_clk domain reset.
    // core_clk is produced by the IP's internal PLL, so it does not exist at
    // power-up. Release rst_in into that domain with async assert / sync
    // release, otherwise the AXI logic can come out of reset before the PLL
    // has locked.
    //------------------------------------------------------------------------
    wire core_clk;
    wire core_clk_rst_n;

    // DDR status, observed on the LEDs rather than exported as pins
    // (see the note in the port list).
    wire ddr_init_done;
    wire pll_lock;
    wire ddrphy_cpd_lock;
    wire ddr_error;
    wire dbg_ddrphy_init_fail;

    rst_sync #(.STAGES(8)) u_core_rst (
        .clk      (core_clk),
        .rst_n_in (rst_in),         // KEY0 is active low; downstream reset is active low
        .rst_n_out(core_clk_rst_n)
    );

    //------------------------------------------------------------------------
    // Pixel domain: 27 MHz board clock -> 74.25 MHz pixel clock (720p60).
    // Both the colourbar source and the HDMI readout run on this clock; the
    // frame buffer crosses it into core_clk inside DMA4DDR_ctrl_v1's async
    // FIFOs, so the two domains must be genuinely independent.
    //------------------------------------------------------------------------
    wire pix_clk;
    wire cfg_clk;
    wire clk25_unused;
    wire pll_locked;

    pll u_pll (
        .clkin1  (sys_clk),
        .clkout0 (pix_clk),         // 74.25 MHz, 720p60 pixel clock
        .clkout1 (cfg_clk),         // 10 MHz, MS7210 I2C timing
        .clkout2 (clk25_unused),    // 25 MHz, unused
        .lock    (pll_locked)
    );

    assign pixclk_out = pix_clk;

    // Pixel-domain power-on reset, generated locally from PLL lock so the
    // 10 MHz MS7210 reset is never used as an async reset in the video domain.
    reg [7:0] pix_por_count;
    always @(posedge pix_clk or negedge pll_locked) begin
        if (!pll_locked)
            pix_por_count <= 8'd0;
        else if (!pix_por_count[7])
            pix_por_count <= pix_por_count + 8'd1;
    end
    wire pix_reset_n = pix_por_count[7];

    //------------------------------------------------------------------------
    // HDMI transmitter (MS7210) I2C init, on the 10 MHz config clock.
    // Release it 1 ms after PLL lock.
    //------------------------------------------------------------------------
    reg [15:0] reset_count;
    always @(posedge cfg_clk or negedge pll_locked) begin
        if (!pll_locked)
            reset_count <= 16'd0;
        else if (reset_count < 16'd10000)
            reset_count <= reset_count + 16'd1;
    end
    assign rstn_out = (reset_count == 16'd10000);

    wire tx_init_done;
    wire rx_init_unused;
    ms72xx_ctl u_ms72xx_ctl (
        .clk          (cfg_clk),
        .rst_n        (rstn_out),
        .init_over_rx (rx_init_unused),
        .init_over    (tx_init_done),
        .iic_scl      (hd_scl),
        .iic_sda      (hd_sda)
    );

    //------------------------------------------------------------------------
    // Colourbar source -> W0, on the pixel clock.
    //------------------------------------------------------------------------
    wire        w0_tuser, w0_tvalid, w0_tlast;
    wire [31:0] w0_tdata;
    wire        w0_tready;
    wire [7:0]  w0_sync_cnt;

    // ddr_init_done is a core_clk signal; synchronise it before using it as an
    // enable in the pixel domain. Held until the DDR controller has trained, so
    // the first pixels are not pushed into a PHY that is still calibrating.
    reg init_done_s1, init_done_s2;
    always @(posedge pix_clk or negedge pix_reset_n) begin
        if (!pix_reset_n) begin
            init_done_s1 <= 1'b0;
            init_done_s2 <= 1'b0;
        end else begin
            init_done_s1 <= ddr_init_done;
            init_done_s2 <= init_done_s1;
        end
    end

    colorbar_gen #(
        .H_ACTIVE (H_ACTIVE),
        .V_ACTIVE (V_ACTIVE)
    ) u_colorbar (
        .pix_clk  (pix_clk),
        .rst_n    (pix_reset_n),
        .enable   (init_done_s2),
        .m_tuser  (w0_tuser),
        .m_tvalid (w0_tvalid),
        .m_tdata  (w0_tdata),
        .m_tlast  (w0_tlast),
        .vs_out   (),
        .hs_out   (),
        .de_out   ()
    );

    //------------------------------------------------------------------------
    // R0 -> HDMI readout, on the pixel clock.
    //------------------------------------------------------------------------
    wire        r0_en;
    wire        r0_tready;
    wire        r0_tuser, r0_tvalid, r0_tlast, r0_vrst;
    wire [31:0] r0_tdata;
    wire [7:0]  r0_sync_cnt;

    hdmi_readout #(
        .H_ACTIVE (H_ACTIVE),
        .V_ACTIVE (V_ACTIVE)
    ) u_readout (
        .pix_clk  (pix_clk),
        .rst_n    (pix_reset_n),
        .s_tready (r0_tready),
        .s_tvalid (r0_tvalid),
        .s_tdata  (r0_tdata),
        .s_tuser  (r0_tuser),
        .s_tlast  (r0_tlast),
        .r0_en    (r0_en),
        .vs_out   (vs_out),
        .hs_out   (hs_out),
        .de_out   (de_out),
        .r_out    (r_out),
        .g_out    (g_out),
        .b_out    (b_out)
    );

    //------------------------------------------------------------------------
    // Status LEDs -- see the port comment for the mapping.
    //
    // Placed after the readout instance because led[5]/led[6] observe the R0
    // stream. The heartbeat distinguishes "DDR is fine but nothing is coming
    // out of R0" from "the whole datapath is dead".
    //------------------------------------------------------------------------
    reg [23:0] hb_div  = 24'd0;
    reg        hb      = 1'b0;
    reg        r0_seen = 1'b0;

    always @(posedge pix_clk or negedge pix_reset_n) begin
        if (!pix_reset_n) begin
            hb_div  <= 24'd0;
            hb      <= 1'b0;
            r0_seen <= 1'b0;
        end else begin
            hb_div <= hb_div + 24'd1;
            if (hb_div == 24'hFF_FFFF)
                hb <= ~hb;
            if (r0_tvalid && r0_tready)
                r0_seen <= 1'b1;      // sticky: any pixel ever received
        end
    end

    assign led[0] = tx_init_done;      // HDMI transmitter initialised
    assign led[1] = ddr_init_done;     // DDR controller finished training
    assign led[2] = ddr_error;         // training never completed
    assign led[3] = pll_lock;          // DDR IP PLL locked
    assign led[4] = ddrphy_cpd_lock;   // PHY clock-phase detection locked
    assign led[5] = hb;                // free-running heartbeat
    assign led[6] = r0_seen;           // sticky: R0 delivered at least one pixel
    assign led[7] = dbg_ddrphy_init_fail;  // PHY training did not converge

    //------------------------------------------------------------------------
    // Debug / calibration control tie-offs -- see the header note. These are
    // INPUTS on the IP and are NOT optional.
    //
    // Values are the vendor example design's defaults (test_ddr.v:384-463):
    //   DFT_CTRL_BUS_0 = 32'h0000_1001 -> bit12 dbg_ddrphy_rst_n = 1
    //   DFT_CTRL_BUS_8 = 32'h0010_0000 -> bit20 ck_dly_en         = 1
    // All other control bits are 0 in the default configuration.
    //------------------------------------------------------------------------
    wire dbg_ddrphy_rst_n  = 1'b1;   // ctrl_bus_0[12] : PHY reset release
    wire dbg_gate_start    = 1'b0;   // ctrl_bus_0[4]
    wire dbg_cpd_start     = 1'b0;   // ctrl_bus_0[8]
    wire dbg_gpll_scan_rst = 1'b0;   // ctrl_bus_0[16]
    wire ck_dly_en         = 1'b1;   // ctrl_bus_8[20]

    //------------------------------------------------------------------------
    // AXI4 write channel -- driven by the colourbar generator (step 2).
    // Parked idle for now.
    //------------------------------------------------------------------------
    wire [AXI_ADDR_WIDTH-1:0]   axi_awaddr;
    wire [AXI_ID_WIDTH-1:0]     axi_awid;
    wire [7:0]                  axi_awlen;
    wire [2:0]                  axi_awsize;
    wire [1:0]                  axi_awburst;
    wire                        axi_awready;
    wire                        axi_awvalid;

    wire [AXI_DATA_WIDTH-1:0]   axi_wdata;
    wire [AXI_DATA_WIDTH/8-1:0] axi_wstrb;
    wire                        axi_wlast;
    wire                        axi_wvalid;
    wire                        axi_wready;

    wire                        axi_bready;
    wire [AXI_ID_WIDTH-1:0]     axi_bid;
    wire [1:0]                  axi_bresp;
    wire                        axi_bvalid;

    //------------------------------------------------------------------------
    // AXI4 read channel -- driven by the HDMI readout (step 3).
    // Parked idle for now.
    //------------------------------------------------------------------------
    wire [AXI_ADDR_WIDTH-1:0]   axi_araddr;
    wire [AXI_ID_WIDTH-1:0]     axi_arid;
    wire [7:0]                  axi_arlen;
    wire [2:0]                  axi_arsize;
    wire [1:0]                  axi_arburst;
    wire                        axi_arvalid;
    wire                        axi_arready;

    wire                        axi_rready;
    wire [AXI_DATA_WIDTH-1:0]   axi_rdata;
    wire                        axi_rvalid;
    wire                        axi_rlast;
    wire [AXI_ID_WIDTH-1:0]     axi_rid;
    wire [1:0]                  axi_rresp;

    //------------------------------------------------------------------------
    // The DDR3 IP
    //------------------------------------------------------------------------
    // NOTE: AXI_ADDR_SHIFT / AXI_ADDR_WIDTH / AXI_DATA_WIDTH are deliberately
    // NOT overridden here. In the generated IP they are declared inside
    // `ifdef AXI_STANDARD_EN, and that macro comes from the IP's own para.vh
    // (`include "./para.vh" at ddr3_bist.v:12). A tool whose include path does
    // not reach the IP directory never sees the macro, so those parameters do
    // not exist and naming them is a hard error.
    //
    // Nothing is lost by leaving them out: their defaults are exactly the
    // values needed here --
    //   AXI_ADDR_SHIFT  = 2
    //   AXI_ADDR_WIDTH  = CTRL_ADDR_WIDTH + AXI_ADDR_SHIFT = 28 + 2 = 30
    //   AXI_DATA_WIDTH  = 8*MEM_DQ_WIDTH = 256
    // CTRL_ADDR_WIDTH and MEM_DQ_WIDTH are outside the ifdef, so they are
    // passed explicitly.
    ddr3_bist #(
        .MEM_ROW_WIDTH     (MEM_ROW_WIDTH),
        .MEM_COLUMN_WIDTH  (MEM_COLUMN_WIDTH),
        .MEM_BANK_WIDTH    (MEM_BANK_WIDTH),
        .MEM_DQ_WIDTH      (MEM_DQ_WIDTH),
        .MEM_DM_WIDTH      (MEM_DQS_WIDTH),
        .MEM_DQS_WIDTH     (MEM_DQS_WIDTH),
        .CTRL_ADDR_WIDTH   (CTRL_ADDR_WIDTH),
        .DEVICE_ID         (DEVICE_ID)
    ) u_ddr3_ip (
        .ref_clk           (ref_clk),
        .resetn            (rst_in),         // KEY0 and IP reset are both active low
        .core_clk          (core_clk),
        .pll_lock          (pll_lock),
        .phy_pll_lock      (),
        .gpll_lock         (),
        .rst_gpll_lock     (),
        .ddrphy_cpd_lock   (ddrphy_cpd_lock),
        .ddr_init_done     (ddr_init_done),
        // The PHY's own "training did not converge" flag. Was left dangling,
        // which both warns (vopt-2718) and throws away the single most useful
        // bring-up signal the IP exports.
        .dbg_ddrphy_init_fail (dbg_ddrphy_init_fail),

        // write channel
        .axi_awaddr        (axi_awaddr),
        .axi_awid          (axi_awid),
        .axi_awlen         (axi_awlen),
        .axi_awsize        (axi_awsize),
        .axi_awburst       (axi_awburst),
        .axi_awready       (axi_awready),
        .axi_awvalid       (axi_awvalid),
        .axi_wdata         (axi_wdata),
        .axi_wstrb         (axi_wstrb),
        .axi_wlast         (axi_wlast),
        .axi_wvalid        (axi_wvalid),
        .axi_wready        (axi_wready),
        .axi_bready        (axi_bready),
        .axi_bid           (axi_bid),
        .axi_bresp         (axi_bresp),
        .axi_bvalid        (axi_bvalid),
        // read channel
        .axi_araddr        (axi_araddr),
        .axi_arid          (axi_arid),
        .axi_arlen         (axi_arlen),
        .axi_arsize        (axi_arsize),
        .axi_arburst       (axi_arburst),
        .axi_arvalid       (axi_arvalid),
        .axi_arready       (axi_arready),
        .axi_rready        (axi_rready),
        .axi_rdata         (axi_rdata),
        .axi_rvalid        (axi_rvalid),
        .axi_rlast         (axi_rlast),
        .axi_rid           (axi_rid),
        .axi_rresp         (axi_rresp),

        // APB debug/config port: unused, parked inactive on a stable clock.
        .apb_clk           (sys_clk),
        .apb_rst_n         (rst_in),
        .apb_sel           (1'b0),
        .apb_enable        (1'b0),
        .apb_addr          (8'h00),
        .apb_write         (1'b0),
        .apb_ready         (),
        .apb_wdata         (16'h0000),
        .apb_rdata         (),

        // debug/calibration control -- must be driven, see above
        .dbg_ddrphy_rst_n  (dbg_ddrphy_rst_n),
        .dbg_gate_start    (dbg_gate_start),
        .dbg_cpd_start     (dbg_cpd_start),
        .dbg_gpll_scan_rst (dbg_gpll_scan_rst),
        .ck_dly_en         (ck_dly_en),

        // remaining calibration overrides: 0 in the vendor default config
        .samp_position_dyn_adj     (1'b0),
        .wrcal_position_dyn_adj    (1'b0),
        .force_read_clk_ctrl       (1'b0),
        .init_samp_position_even   ({8*MEM_DQS_WIDTH{1'b0}}),
        .init_samp_position_odd    ({8*MEM_DQS_WIDTH{1'b0}}),
        .init_wrcal_position       ({8*MEM_DQS_WIDTH{1'b0}}),
        .init_slip_step            ({4*MEM_DQS_WIDTH{1'b0}}),
        .init_read_clk_ctrl        ({3*MEM_DQS_WIDTH{1'b0}}),
        .init_ck_dly_step          (8'h00),
        .debug_cpd_offset          (10'h000),
        .debug_cpd_offset_adj      (1'b0),
        .debug_cpd_offset_dir      (1'b0),

        // DDR3 device
        .mem_rst_n         (mem_rst_n),
        .mem_ck            (mem_ck),
        .mem_ck_n          (mem_ck_n),
        .mem_cke           (mem_cke),
        .mem_cs_n          (mem_cs_n),
        .mem_ras_n         (mem_ras_n),
        .mem_cas_n         (mem_cas_n),
        .mem_we_n          (mem_we_n),
        .mem_odt           (mem_odt),
        .mem_a             (mem_a),
        .mem_ba            (mem_ba),
        .mem_dq            (mem_dq),
        .mem_dqs           (mem_dqs),
        .mem_dqs_n         (mem_dqs_n),
        .mem_dm            (mem_dm)
    );

    //------------------------------------------------------------------------
    // Frame buffer index (double buffering)
    //
    // I_W0_buf / I_R0_buf are INPUTS on DMA4DDR_ctrl_v1 -- the controller does
    // NOT export its buffer index (O_fdma_wbuf is an internal debug register,
    // not a port), so the integrator generates it. The write side takes the
    // current buffer; the read side takes the same index delayed by one buffer
    // through uisetvbuf, so the display reads the frame written one buffer ago
    // while the sensor writes the current one.
    //------------------------------------------------------------------------
    localparam integer N_BUFS = 3;      // must match W0_BUFSIZE / R0_BUFSIZE

    // The frame counter lives in the PIXEL domain, where w0_tuser is generated,
    // and is handed to the core_clk domain as a one-hot ring.
    //
    // Two reasons for that shape rather than a binary counter sampled directly:
    //   * a one-cycle tuser pulse cannot be reliably sampled by an unrelated
    //     clock, so the count has to be done where the pulse is born;
    //   * a binary 0/1/2 counter changes two bits at the 1->2 and 2->0 edges,
    //     so an asynchronous sample could land on an out-of-range value. A
    //     one-hot ring only ever moves one bit at a time, and is decoded after
    //     synchronisation.
    reg [N_BUFS-1:0] wr_ring = 3'b001;
    reg              w0_tuser_d;

    always @(posedge pix_clk or negedge pix_reset_n) begin
        if (!pix_reset_n) begin
            wr_ring    <= 3'b001;
            w0_tuser_d <= 1'b0;
        end else begin
            w0_tuser_d <= w0_tuser;
            if (w0_tuser && !w0_tuser_d)
                wr_ring <= {wr_ring[N_BUFS-2:0], wr_ring[N_BUFS-1]};   // rotate
        end
    end

    // Two-flop synchroniser into core_clk, then decode.
    reg [N_BUFS-1:0] wr_ring_s1, wr_ring_s2;
    always @(posedge core_clk or negedge core_clk_rst_n) begin
        if (!core_clk_rst_n) begin
            wr_ring_s1 <= 3'b001;
            wr_ring_s2 <= 3'b001;
        end else begin
            wr_ring_s1 <= wr_ring;
            wr_ring_s2 <= wr_ring_s1;
        end
    end

    reg [7:0] wr_bufn;
    always @(*) begin
        case (wr_ring_s2)
            3'b001:  wr_bufn = 8'd0;
            3'b010:  wr_bufn = 8'd1;
            3'b100:  wr_bufn = 8'd2;
            default: wr_bufn = 8'd0;      // unreachable: one-hot ring
        endcase
    end

    wire [7:0] rd_bufn;

    uisetvbuf #(
        .BUF_DELAY (1),
        .BUF_LENTH (N_BUFS)
    ) u_bufn_delay (
        .I_bufn (wr_bufn),
        .O_bufn (rd_bufn)
    );

    //------------------------------------------------------------------------
    // The DMA / frame-buffer controller
    //------------------------------------------------------------------------
    DMA4DDR_ctrl_v1 #(
        .AXI_DATA_WIDTH   (AXI_DATA_WIDTH),
        .AXI_ADDR_WIDTH   (AXI_ADDR_WIDTH),
        .AXI_ID_WIDTH     (AXI_ID_WIDTH),

        .ENABLE_W0        (1),
        .ENABLE_R0        (1),
        .ENABLE_W1        (0),
        .ENABLE_W2        (0),
        .ENABLE_W3        (0),
        .ENABLE_R1        (0),
        .ENABLE_R2        (0),
        .ENABLE_R3        (0),
        .ENABLE_R4        (0),

        .W0_DATAWIDTH     (32),
        .W0_XSIZE         (H_ACTIVE),
        .W0_XSTRIDE       (H_ACTIVE),
        .W0_YSIZE         (V_ACTIVE),
        .W0_XDIV          (2),
        .W0_BUFSIZE       (N_BUFS),
        .W0_BASEADDR      (30'h0),

        .R0_DATAWIDTH     (32),
        .R0_XSIZE         (H_ACTIVE),
        .R0_XSTRIDE       (H_ACTIVE),
        .R0_YSIZE         (V_ACTIVE),
        .R0_XDIV          (2),
        .R0_BUFSIZE       (N_BUFS),
        .R0_BASEADDR      (30'h0)
    ) u_dma (
        // M_AXI_ACLK / M_AXI_ARESETn are NOT the controller's clock. No always
        // block in DMA4DDR_ctrl_v1.v uses them; they are kept for interface
        // symmetry only. The real clock is I_ui_clk -- every register on the
        // AXI/FDMA/video-FIFO path is `always @(posedge I_ui_clk)`, and every
        // sub-module (uiFDMA, WFIFO_VIDEO, RFIFO_VIDEO) is clocked from it.
        //
        // Leaving I_ui_clk/I_ui_rstn unconnected ties them to 0, which holds the
        // entire controller in permanent reset and unclocked: DDR still trains
        // and the LEDs still look plausible, but O_R0_tvalid never asserts and
        // the HDMI output is a permanent black screen. Synthesis sees it as
        // r_out/g_out/b_out stuck at constant 0.
        //
        // It is the IP's core_clk because that is the clock the M_AXI_* port
        // talks to the HMIC_S IP on.
        .I_ui_clk         (core_clk),
        .I_ui_rstn        (core_clk_rst_n),
        .sys_rst_n        (core_clk_rst_n),

        .M_AXI_ACLK       (core_clk),
        .M_AXI_ARESETn    (core_clk_rst_n),

        .M_AXI_AWID       (axi_awid),
        .M_AXI_AWADDR     (axi_awaddr),
        .M_AXI_AWLEN      (axi_awlen),
        .M_AXI_AWSIZE     (axi_awsize),
        .M_AXI_AWBURST    (axi_awburst),
        .M_AXI_AWLOCK     (),
        .M_AXI_AWCACHE    (),
        .M_AXI_AWPROT     (),
        .M_AXI_AWQOS      (),
        .M_AXI_AWVALID    (axi_awvalid),
        .M_AXI_AWREADY    (axi_awready),

        .M_AXI_WDATA      (axi_wdata),
        .M_AXI_WSTRB      (axi_wstrb),
        .M_AXI_WLAST      (axi_wlast),
        .M_AXI_WVALID     (axi_wvalid),
        .M_AXI_WREADY     (axi_wready),

        .M_AXI_BID        (axi_bid),
        .M_AXI_BRESP      (axi_bresp),
        .M_AXI_BVALID     (axi_bvalid),
        .M_AXI_BREADY     (axi_bready),

        .M_AXI_ARID       (axi_arid),
        .M_AXI_ARADDR     (axi_araddr),
        .M_AXI_ARLEN      (axi_arlen),
        .M_AXI_ARSIZE     (axi_arsize),
        .M_AXI_ARBURST    (axi_arburst),
        .M_AXI_ARLOCK     (),
        .M_AXI_ARCACHE    (),
        .M_AXI_ARPROT     (),
        .M_AXI_ARQOS      (),
        .M_AXI_ARVALID    (axi_arvalid),
        .M_AXI_ARREADY    (axi_arready),

        .M_AXI_RID        (axi_rid),
        .M_AXI_RDATA      (axi_rdata),
        .M_AXI_RRESP      (axi_rresp),
        .M_AXI_RLAST      (axi_rlast),
        .M_AXI_RVALID     (axi_rvalid),
        .M_AXI_RREADY     (axi_rready),

        // ---- W0 pixel stream (from the colourbar generator) -------------
        // wclk is the PIXEL clock, not core_clk: the async FIFO inside the
        // controller is what crosses into the DDR domain.
        .I_W0_en          (1'b1),
        .I_W0_wclk        (pix_clk),
        .I_W0_tuser       (w0_tuser),
        .I_W0_tvalid      (w0_tvalid),
        .I_W0_tdata       (w0_tdata),
        .I_W0_tlast       (w0_tlast),
        .O_W0_tready      (w0_tready),
        .O_W0_sync_cnt    (w0_sync_cnt),
        .I_W0_buf         (wr_bufn),

        // ---- R0 pixel stream (to the HDMI readout) ----------------------
        .I_R0_en          (r0_en),
        .I_R0_rclk        (pix_clk),
        .I_R0_tready      (r0_tready),
        .O_R0_tuser       (r0_tuser),
        .O_R0_tvalid      (r0_tvalid),
        .O_R0_tdata       (r0_tdata),
        .O_R0_vrst        (r0_vrst),
        .O_R0_tlast       (r0_tlast),
        .O_R0_sync_cnt    (r0_sync_cnt),
        .I_R0_buf         (rd_bufn)
    );

    //------------------------------------------------------------------------
    // Init watchdog: raise ddr_error if the controller never finishes training.
    // A silent DDR failure is otherwise indistinguishable from a dead datapath
    // on the bench.
    //------------------------------------------------------------------------
    reg [31:0] wdog_cnt = 32'd0;
    reg        init_failed = 1'b0;

    always @(posedge sys_clk) begin
        if (!rst_in) begin
            wdog_cnt    <= 32'd0;
            init_failed <= 1'b0;
        end else if (!ddr_init_done && !init_failed) begin
            if (wdog_cnt >= INIT_WDOG_CYCLES[31:0])
                init_failed <= 1'b1;
            else
                wdog_cnt <= wdog_cnt + 32'd1;
        end
    end

    assign ddr_error = init_failed;

endmodule


//----------------------------------------------------------------------------
// Async-assert / sync-release reset for the core_clk domain.
//----------------------------------------------------------------------------
module rst_sync #(
    parameter integer STAGES = 8
)(
    input  wire clk,
    input  wire rst_n_in,
    output wire rst_n_out
);
    reg [STAGES-1:0] sync;

    always @(posedge clk or negedge rst_n_in) begin
        if (!rst_n_in)
            sync <= {STAGES{1'b0}};
        else
            sync <= {sync[STAGES-2:0], 1'b1};
    end

    assign rst_n_out = sync[STAGES-1];

endmodule
