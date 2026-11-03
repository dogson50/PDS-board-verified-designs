// SPDX-License-Identifier: BSD-3-Clause
// CPU storage boundary for the board-level SoC.
//
// The physical DDR AXI master belongs exclusively to DMA4DDR_ctrl_v1.  This
// wrapper exposes the CPU side as three DMA streams: I-cache fills use R3,
// D-cache/load fills use R2, and D-cache writebacks use W1.  Boot addresses
// are handled locally by one shared dual-port Boot SRAM.
`include "soc_address_map.vh"

module cpu_ddr_storage_subsystem #(
    parameter integer ENABLE_NPU=0,
    parameter [31:0] RESET_VECTOR_ADDR = 32'h00002000,
    parameter BOOT_INIT_FILE = "",
    parameter integer UART_CLOCK_HZ = 125_000_000,
    parameter integer UART_BAUD_RATE = 921_600,
    parameter integer SD_CLOCK_HZ = 125_000_000,
    parameter integer SD_DATA_CLK_HZ = 6_250_000,
    // Default preserves the legacy port/reset relationship. The board may
    // provide an independent cycle-identical physical reset-release driver.
    parameter PERIPHERAL_RESET_SEPARATE = 0,
    parameter integer SD_IO_PIPELINE = 0,
    // The normal application map keeps shared DDR/DMA buffers uncached and
    // gives the CPU a private cacheable DDR window.  A small local-memory
    // benchmark may override these two bounds, but that is a deliberate
    // coherency choice: a DMA writer must never update an address covered by
    // this cache without an explicit flush/invalidate protocol.
    // Independent CPU/cache clock is opt-in; default keeps legacy fabric-clock wiring.
    parameter CPU_ASYNC_CLOCK = 0,
    // Same-clock CPU/cache bypasses payload FIFOs while retaining HALT drain.
    parameter CPU_SYNC_DRAIN_HALT = 1,
    // Optional same-clock R stages; asynchronous CPU mode is unchanged.
    parameter CPU_REGISTER_I_READ_RESP = 0,
    parameter CPU_REGISTER_D_READ_RESP = 0,
    parameter CPU_REGISTER_I_WRITE_RESP = 0,
    parameter CPU_REGISTER_D_WRITE_RESP = 0,
    parameter CPU_CDC_FIFO_ADDR_WIDTH = 3,
    parameter CPU_SUPPORT_LOAD_BYPASS = 0,
    parameter CPU_SUPPORT_MUL_BYPASS = 0,
    parameter CPU_SUPPORT_MUL_E1_BYPASS = 0,
    parameter CPU_REGISTER_MEM_COMPLETE = 1,
    parameter CPU_EXTRA_DECODE_STAGE = 1,
    parameter CPU_USE_PARTIAL_MULTIPLIER = 1,
    parameter CPU_MUL_REDUCE_AT_WB = 0,
    parameter CPU_REGISTERED_BRANCH_REDIRECT = 0,
    parameter CPU_REGISTER_DIV_COMPLETE = 0,
    parameter CPU_SUPPORT_REGFILE_DISTRIBUTED = 0,
    parameter CPU_ENABLE_BRANCH_PREDICTOR = 0,
    parameter CPU_ENABLE_BRANCH_PREDICTOR_REDIRECT = 0,
    parameter integer CPU_L2_ENABLE = 0,
    parameter integer CPU_L2_INDEX_BITS = 11,
    parameter [31:0] CPU_CACHE_ADDR_MIN = `SOC_CPU_PRIVATE_CACHE_BASE,
    parameter [31:0] CPU_CACHE_ADDR_MAX = `SOC_CPU_PRIVATE_CACHE_LIMIT,
    parameter CPU_CACHE_BOOT_ENABLE = 1,
    parameter CPU_CACHE_DMA_ENABLE = 1,
    parameter CPU_CHECK_EXECUTE = 1
) (

    // NPU control endpoint, synchronous to the peripheral/core clock.
    output wire npu_wr_valid_o,input wire npu_wr_ready_i,
    output wire [11:0] npu_wr_addr_o,output wire [31:0] npu_wr_data_o,
    input wire npu_wr_rsp_valid_i,output wire npu_wr_rsp_ready_o,
    output wire npu_rd_valid_o,input wire npu_rd_ready_i,
    output wire [11:0] npu_rd_addr_o,input wire [31:0] npu_rd_data_i,
    input wire npu_rd_rsp_valid_i,output wire npu_rd_rsp_ready_o,
    input wire clk_i, input wire rst_i, input wire ddr_init_done_i,
    input wire peripheral_rst_i, // used only when PERIPHERAL_RESET_SEPARATE != 0
    input wire cpu_clk_i, // used only when CPU_ASYNC_CLOCK != 0
    input wire cpu_intr_i, input wire cpu_timer_intr_i,
    input wire uart_rxd_i, output wire uart_txd_o,

    // CPU-controlled ZJY350P20CTG21 LCD pins.
    output wire lcd_blk_o, output wire lcd_res_o, output wire lcd_cs_o,
    output wire lcd_dc_o, output wire lcd_wr_o, output wire lcd_rd_o,
    output wire [7:0] lcd_d_o, output wire lcd_cres_o, output wire lcd_cint_o,
    output wire lcd_cint_oe_o, output wire lcd_cscl_o, output wire lcd_csda_o,
    input wire [7:0] lcd_d_i,
    // Asynchronous GT911 INT pin (also driven during address selection).
    input wire touch_int_i,


    // Native SD card pins.  The controller uses the CMD line and all four
    // DAT lines in the card data phase; the board wrapper is responsible for
    // assigning these ports to the actual socket pins and external pull-ups.
    output wire sdclk_o, inout wire sdcmd_io, inout wire [3:0] sddat_io,

    // Software-controlled LED override.  The board top keeps its useful DDR
    // diagnostics as the default display and selects this value after the
    // CPU writes LED_CTRL.EN through the MMIO peripheral window.
    output wire [7:0] led_bus_value_o, output wire led_bus_override_o,

    // SD direct-to-DDR W2 stream.  The SD CSR block owns the command and
    // emits this stream; DMA4DDR_ctrl_v1 remains the only physical DDR AXI
    // master at the board boundary.
    output wire [31:0] dma_w2_addr_base_o,
    output wire [31:0] dma_w2_filesize_o,
    output wire dma_w2_write_start_o,
    output wire dma_w2_tvalid_o, input wire dma_w2_tready_i,
    output wire [31:0] dma_w2_tdata_o, output wire [3:0] dma_w2_tstrb_o,
    input wire dma_w2_done_i,
    input wire dma_w2_error_i,

    // I-cache line fills through DMA R3 (32-bit AXIS).
    output wire [31:0] dma_r3_addr_base_o,
    output wire [31:0] dma_r3_filesize_o,
    output wire dma_r3_read_start_o,
    input wire dma_r3_tvalid_i, output wire dma_r3_tready_o,
    input wire [31:0] dma_r3_tdata_i, input wire dma_r3_tlast_i,

    // D-cache/load reads through DMA R2 (32-bit AXIS).
    output wire [31:0] dma_r2_addr_base_o,
    output wire [31:0] dma_r2_filesize_o,
    output wire dma_r2_read_start_o,
    input wire dma_r2_tvalid_i, output wire dma_r2_tready_o,
    input wire [31:0] dma_r2_tdata_i, input wire dma_r2_tlast_i,

    // D-cache writebacks through DMA W1 (32-bit AXIS).
    output wire [31:0] dma_w1_addr_base_o,
    output wire [31:0] dma_w1_filesize_o,
    output wire dma_w1_write_start_o,
    output wire dma_w1_tvalid_o, input wire dma_w1_tready_i,
    output wire [31:0] dma_w1_tdata_o, output wire [3:0] dma_w1_tstrb_o,
    input wire dma_w1_done_i, input wire dma_w1_error_i
);
    wire l2_maint_valid,l2_maint_ready,l2_maint_done,l2_maint_error;
    wire [1:0] l2_maint_cmd;
    wire [31:0] l2_maint_addr;
    // This candidate fixes CPU/cache/fabric to the same 200 MHz domain.
    // D004 PMA is generated; legacy CPU tuning parameters do not configure it.
    reg [63:0] d2el_time;
    always @(posedge clk_i) if(rst_i) d2el_time<=0; else d2el_time<=d2el_time+1'b1;
    // CPU AXI masters.  cpu_subsystem contains the I/D caches; these are the
    // post-cache 32-bit AXI transactions presented to the storage fabric.
    wire i_awvalid, i_awready; wire [31:0] i_awaddr; wire [3:0] i_awid;
    wire [7:0] i_awlen; wire [2:0] i_awsize; wire [1:0] i_awburst;
    wire i_awlock; wire [3:0] i_awcache; wire [2:0] i_awprot;
    wire [3:0] i_awqos, i_awregion; wire i_wvalid, i_wready;
    wire [31:0] i_wdata; wire [3:0] i_wstrb; wire i_wlast;
    wire i_bvalid, i_bready; wire [1:0] i_bresp; wire [3:0] i_bid;
    wire i_arvalid, i_arready; wire [31:0] i_araddr; wire [3:0] i_arid;
    wire [7:0] i_arlen; wire [2:0] i_arsize; wire [1:0] i_arburst;
    wire i_arlock; wire [3:0] i_arcache; wire [2:0] i_arprot;
    wire [3:0] i_arqos, i_arregion; wire i_rvalid, i_rready;
    wire [31:0] i_rdata; wire [1:0] i_rresp; wire [3:0] i_rid; wire i_rlast;

    wire d_awvalid, d_awready; wire [31:0] d_awaddr; wire [3:0] d_awid;
    wire [7:0] d_awlen; wire [2:0] d_awsize; wire [1:0] d_awburst;
    wire d_awlock; wire [3:0] d_awcache; wire [2:0] d_awprot;
    wire [3:0] d_awqos, d_awregion; wire d_wvalid, d_wready;
    wire [31:0] d_wdata; wire [3:0] d_wstrb; wire d_wlast;
    wire d_bvalid, d_bready; wire [1:0] d_bresp; wire [3:0] d_bid;
    wire d_arvalid, d_arready; wire [31:0] d_araddr; wire [3:0] d_arid;
    wire [7:0] d_arlen; wire [2:0] d_arsize; wire [1:0] d_arburst;
    wire d_arlock; wire [3:0] d_arcache; wire [2:0] d_arprot;
    wire [3:0] d_arqos, d_arregion; wire d_rvalid, d_rready;
    wire [31:0] d_rdata; wire [1:0] d_rresp; wire [3:0] d_rid; wire d_rlast;

    // Unified L2 downstream AXI at the fabric clock. The i/d wires are the
    // post-CDC CPU-facing side; these l2_m_* wires feed the existing storage
    // endpoints after cacheable line filtering.
    wire l2_m_i_awvalid, l2_m_i_awready; wire [31:0] l2_m_i_awaddr; wire [3:0] l2_m_i_awid;
    wire [7:0] l2_m_i_awlen; wire [2:0] l2_m_i_awsize; wire [1:0] l2_m_i_awburst;
    wire l2_m_i_awlock; wire [3:0] l2_m_i_awcache; wire [2:0] l2_m_i_awprot;
    wire [3:0] l2_m_i_awqos, l2_m_i_awregion; wire l2_m_i_wvalid, l2_m_i_wready;
    wire [31:0] l2_m_i_wdata; wire [3:0] l2_m_i_wstrb; wire l2_m_i_wlast;
    wire l2_m_i_bvalid, l2_m_i_bready; wire [1:0] l2_m_i_bresp; wire [3:0] l2_m_i_bid;
    wire l2_m_i_arvalid, l2_m_i_arready; wire [31:0] l2_m_i_araddr; wire [3:0] l2_m_i_arid;
    wire [7:0] l2_m_i_arlen; wire [2:0] l2_m_i_arsize; wire [1:0] l2_m_i_arburst;
    wire l2_m_i_arlock; wire [3:0] l2_m_i_arcache; wire [2:0] l2_m_i_arprot;
    wire [3:0] l2_m_i_arqos, l2_m_i_arregion; wire l2_m_i_rvalid, l2_m_i_rready;
    wire [31:0] l2_m_i_rdata; wire [1:0] l2_m_i_rresp; wire [3:0] l2_m_i_rid; wire l2_m_i_rlast;

    wire l2_m_d_awvalid, l2_m_d_awready; wire [31:0] l2_m_d_awaddr; wire [3:0] l2_m_d_awid;
    wire [7:0] l2_m_d_awlen; wire [2:0] l2_m_d_awsize; wire [1:0] l2_m_d_awburst;
    wire l2_m_d_awlock; wire [3:0] l2_m_d_awcache; wire [2:0] l2_m_d_awprot;
    wire [3:0] l2_m_d_awqos, l2_m_d_awregion; wire l2_m_d_wvalid, l2_m_d_wready;
    wire [31:0] l2_m_d_wdata; wire [3:0] l2_m_d_wstrb; wire l2_m_d_wlast;
    wire l2_m_d_bvalid, l2_m_d_bready; wire [1:0] l2_m_d_bresp; wire [3:0] l2_m_d_bid;
    wire l2_m_d_arvalid, l2_m_d_arready; wire [31:0] l2_m_d_araddr; wire [3:0] l2_m_d_arid;
    wire [7:0] l2_m_d_arlen; wire [2:0] l2_m_d_arsize; wire [1:0] l2_m_d_arburst;
    wire l2_m_d_arlock; wire [3:0] l2_m_d_arcache; wire [2:0] l2_m_d_arprot;
    wire [3:0] l2_m_d_arqos, l2_m_d_arregion; wire l2_m_d_rvalid, l2_m_d_rready;
    wire [31:0] l2_m_d_rdata; wire [1:0] l2_m_d_rresp; wire [3:0] l2_m_d_rid; wire l2_m_d_rlast;

    // CPU-domain AXI masters before request gating / optional CDC. These are the
    // post-cache 32-bit AXI transactions from the actual CPU/cache island.
    wire c_i_awvalid, c_i_awready; wire [31:0] c_i_awaddr; wire [3:0] c_i_awid;
    wire [7:0] c_i_awlen; wire [2:0] c_i_awsize; wire [1:0] c_i_awburst;
    wire c_i_awlock; wire [3:0] c_i_awcache; wire [2:0] c_i_awprot;
    wire [3:0] c_i_awqos, c_i_awregion; wire c_i_wvalid, c_i_wready;
    wire [31:0] c_i_wdata; wire [3:0] c_i_wstrb; wire c_i_wlast;
    wire c_i_bvalid, c_i_bready; wire [1:0] c_i_bresp; wire [3:0] c_i_bid;
    wire c_i_arvalid, c_i_arready; wire [31:0] c_i_araddr; wire [3:0] c_i_arid;
    wire [7:0] c_i_arlen; wire [2:0] c_i_arsize; wire [1:0] c_i_arburst;
    wire c_i_arlock; wire [3:0] c_i_arcache; wire [2:0] c_i_arprot;
    wire [3:0] c_i_arqos, c_i_arregion; wire c_i_rvalid, c_i_rready;
    wire [31:0] c_i_rdata; wire [1:0] c_i_rresp; wire [3:0] c_i_rid; wire c_i_rlast;

    wire c_d_awvalid, c_d_awready; wire [31:0] c_d_awaddr; wire [3:0] c_d_awid;
    wire [7:0] c_d_awlen; wire [2:0] c_d_awsize; wire [1:0] c_d_awburst;
    wire c_d_awlock; wire [3:0] c_d_awcache; wire [2:0] c_d_awprot;
    wire [3:0] c_d_awqos, c_d_awregion; wire c_d_wvalid, c_d_wready;
    wire [31:0] c_d_wdata; wire [3:0] c_d_wstrb; wire c_d_wlast;
    wire c_d_bvalid, c_d_bready; wire [1:0] c_d_bresp; wire [3:0] c_d_bid;
    wire c_d_arvalid, c_d_arready; wire [31:0] c_d_araddr; wire [3:0] c_d_arid;
    wire [7:0] c_d_arlen; wire [2:0] c_d_arsize; wire [1:0] c_d_arburst;
    wire c_d_arlock; wire [3:0] c_d_arcache; wire [2:0] c_d_arprot;
    wire [3:0] c_d_arqos, c_d_arregion; wire c_d_rvalid, c_d_rready;
    wire [31:0] c_d_rdata; wire [1:0] c_d_rresp; wire [3:0] c_d_rid; wire c_d_rlast;

    // MMIO UART endpoint routed beside Dmemory_subsystem.  The endpoint is
    // byte-oriented internally, but the interconnect presents a normal
    // single-beat 32-bit AXI slave to the CPU.
    wire p_awvalid, p_awready; wire [31:0] p_awaddr; wire [3:0] p_awid;
    wire [7:0] p_awlen; wire [2:0] p_awsize; wire [1:0] p_awburst;
    wire p_awlock; wire [3:0] p_awcache; wire [2:0] p_awprot;
    wire [3:0] p_awqos, p_awregion; wire p_wvalid, p_wready;
    wire [31:0] p_wdata; wire [3:0] p_wstrb; wire p_wlast;
    wire p_bvalid, p_bready; wire [1:0] p_bresp; wire [3:0] p_bid;
    wire p_arvalid, p_arready; wire [31:0] p_araddr; wire [3:0] p_arid;
    wire [7:0] p_arlen; wire [2:0] p_arsize; wire [1:0] p_arburst;
    wire p_arlock; wire [3:0] p_arcache; wire [2:0] p_arprot;
    wire [3:0] p_arqos, p_arregion; wire p_rvalid, p_rready;
    wire [31:0] p_rdata; wire [1:0] p_rresp; wire [3:0] p_rid; wire p_rlast;

    // Shared physical UART streams.  The loader owns the stream only after
    // BREAK + PING; ordinary application bytes remain transparent otherwise.
    wire uart_rx_valid, uart_rx_error, uart_break;
    wire [7:0] uart_rx_data;
    wire loader_entry_request;
    wire uart_remote_suppress, uart_loader_active, uart_loader_owns_tx;
    wire loader_tx_valid, loader_tx_ready; wire [7:0] loader_tx_data;
    wire app_tx_valid, app_tx_ready; wire [7:0] app_tx_data;
    wire app_rx_valid = uart_rx_valid && !uart_remote_suppress && !uart_loader_active;
    wire [7:0] app_rx_data = uart_rx_data;
    wire uart_rx_irq;
    wire uart_phy_idle;
    wire loader_cpu_run;
    wire loader_mem_en, loader_mem_ready, loader_mem_error; wire [3:0] loader_mem_we;
    wire [13:0] loader_mem_addr; wire [31:0] loader_mem_wdata;
    wire [31:0] loader_bytes_written; wire [7:0] loader_status;
    wire cpu_bus_idle;
    wire loader_quiesce_request, loader_run_request;
    wire async_cpu_reset, async_loader_owns, async_halt_ack;
    localparam CPU_DRAIN_HALT = (CPU_ASYNC_CLOCK != 0) || (CPU_SYNC_DRAIN_HALT != 0);
    wire cpu_clk_domain = (CPU_ASYNC_CLOCK != 0) ? cpu_clk_i : clk_i;
    wire cpu_rst_i = CPU_DRAIN_HALT ? async_cpu_reset : (rst_i || !loader_cpu_run);
    wire cpu_irq, cpu_timer_irq;
    wire machine_timer_irq;
    wire touch_irq, touch_irq_enable, touch_irq_sample, touch_irq_ready;
    wire [1:0] touch_irq_mode;
    soc_touch_irq u_touch_irq (
        .clk_i(clk_i), .rst_i(rst_i), .int_i(touch_int_i),
        .drive_i(lcd_cint_oe_o), .panel_reset_i(!lcd_res_o),
        .enable_i(touch_irq_enable), .mode_i(touch_irq_mode),
        .irq_o(touch_irq), .sample_o(touch_irq_sample), .ready_o(touch_irq_ready)
    );

    // External IRQ source map:
    //   bit 0 = UART RX, bit 1 = legacy cpu_intr_i (NPU),
    //   bit 2 = GT911 touch INT (software selects trigger), bits 31:3 reserved.
    // The controller is clocked by the fabric clock; async CPU mode below
    // synchronizes its aggregate irq_o into the CPU clock domain.
    wire [31:0] irq_sources = {29'd0, touch_irq, cpu_intr_i, uart_rx_irq};
    wire [31:0] irq_pending;
    wire [31:0] irq_clear;
    wire irq_eoi;
    wire irq_controller_o;
    soc_irq_controller #(.IRQ_COUNT(32), .PRIORITY_WIDTH(5),
                         .NESTING_DEPTH(4), .USE_PRIORITY_INPUT(0)) u_irq_controller (
        .clk_i(clk_i), .rst_i(rst_i), .irq_i(irq_sources),
        .irq_o(irq_controller_o), .irq_clear_i(irq_clear),
        .pending_o(irq_pending), .priority_i(160'd0), .irq_eoi_i(irq_eoi),
        .active_o(), .active_id_o(), .active_priority_o()
    );



    // UART download writes are injected as one-beat D-AXI transactions.  The
    // CPU/cache is held in reset only after drain in asynchronous mode, so the
    // simple priority mux cannot interleave CPU and loader write responses.
    wire loader_axi_busy;
    wire l_awvalid, l_awready; wire [31:0] l_awaddr; wire [3:0] l_awid;
    wire [7:0] l_awlen; wire [2:0] l_awsize; wire [1:0] l_awburst;
    wire l_awlock; wire [3:0] l_awcache; wire [2:0] l_awprot;
    wire [3:0] l_awqos, l_awregion; wire l_wvalid, l_wready;
    wire [31:0] l_wdata; wire [3:0] l_wstrb; wire l_wlast;
    wire l_bvalid, l_bready; wire [1:0] l_bresp; wire [3:0] l_bid;
    wire loader_route = CPU_DRAIN_HALT ? async_loader_owns :
                        (uart_loader_active && !loader_cpu_run);

    wire fabric_awvalid, fabric_awready; wire [31:0] fabric_awaddr; wire [3:0] fabric_awid;
    wire [7:0] fabric_awlen; wire [2:0] fabric_awsize; wire [1:0] fabric_awburst;
    wire fabric_awlock; wire [3:0] fabric_awcache; wire [2:0] fabric_awprot;
    wire [3:0] fabric_awqos, fabric_awregion; wire fabric_wvalid, fabric_wready;
    wire [31:0] fabric_wdata; wire [3:0] fabric_wstrb; wire fabric_wlast;
    wire fabric_bvalid, fabric_bready; wire [1:0] fabric_bresp; wire [3:0] fabric_bid;
    wire [63:0] d2el_cpu_time;
    generate if (CPU_ASYNC_CLOCK != 0) begin : g_rdtime_async
        soc_rdtime_cdc u_rdtime(
            .source_clk_i(clk_i), .source_rst_i(rst_i), .source_time_i(d2el_time),
            .cpu_clk_i(cpu_clk_domain), .cpu_rst_i(cpu_rst_i), .rdtime_o(d2el_cpu_time));
    end else begin : g_rdtime_sync
        assign d2el_cpu_time=d2el_time;
    end endgenerate
    D2elCpuAxi u_cpu(.clk(cpu_clk_domain),
        .reset(cpu_rst_i),
        .rdtime(d2el_cpu_time),
        .timer_irq(cpu_timer_irq),
        .software_irq(1'b0),
        .external_irq(cpu_irq),
        .i_arvalid(c_i_arvalid),
        .i_arready(c_i_arready),
        .i_araddr(c_i_araddr),
        .i_arid(c_i_arid),
        .i_arlen(c_i_arlen),
        .i_arsize(c_i_arsize),
        .i_arburst(c_i_arburst),
        .i_arcache(c_i_arcache),
        .i_arprot(c_i_arprot),
        .i_rvalid(c_i_rvalid),
        .i_rready(c_i_rready),
        .i_rdata(c_i_rdata),
        .i_rid(c_i_rid),
        .i_rresp(c_i_rresp),
        .i_rlast(c_i_rlast),
        .i_awvalid(c_i_awvalid),
        .i_awready(c_i_awready),
        .i_awaddr(c_i_awaddr),
        .i_awid(c_i_awid),
        .i_awlen(c_i_awlen),
        .i_awsize(c_i_awsize),
        .i_awburst(c_i_awburst),
        .i_awcache(c_i_awcache),
        .i_awprot(c_i_awprot),
        .i_wvalid(c_i_wvalid),
        .i_wready(c_i_wready),
        .i_wdata(c_i_wdata),
        .i_wstrb(c_i_wstrb),
        .i_wlast(c_i_wlast),
        .i_bvalid(c_i_bvalid),
        .i_bready(c_i_bready),
        .i_bid(c_i_bid),
        .i_bresp(c_i_bresp),
        .d_arvalid(c_d_arvalid),
        .d_arready(c_d_arready),
        .d_araddr(c_d_araddr),
        .d_arid(c_d_arid),
        .d_arlen(c_d_arlen),
        .d_arsize(c_d_arsize),
        .d_arburst(c_d_arburst),
        .d_arcache(c_d_arcache),
        .d_arprot(c_d_arprot),
        .d_rvalid(c_d_rvalid),
        .d_rready(c_d_rready),
        .d_rdata(c_d_rdata),
        .d_rid(c_d_rid),
        .d_rresp(c_d_rresp),
        .d_rlast(c_d_rlast),
        .d_awvalid(c_d_awvalid),
        .d_awready(c_d_awready),
        .d_awaddr(c_d_awaddr),
        .d_awid(c_d_awid),
        .d_awlen(c_d_awlen),
        .d_awsize(c_d_awsize),
        .d_awburst(c_d_awburst),
        .d_awcache(c_d_awcache),
        .d_awprot(c_d_awprot),
        .d_wvalid(c_d_wvalid),
        .d_wready(c_d_wready),
        .d_wdata(c_d_wdata),
        .d_wstrb(c_d_wstrb),
        .d_wlast(c_d_wlast),
        .d_bvalid(c_d_bvalid),
        .d_bready(c_d_bready),
        .d_bid(c_d_bid),
        .d_bresp(c_d_bresp));
    assign c_i_awlock=1'b0;
    assign c_i_awqos=4'b0;
    assign c_i_awregion=4'b0;
    assign c_i_arlock=1'b0;
    assign c_i_arqos=4'b0;
    assign c_i_arregion=4'b0;
    assign c_d_awlock=1'b0;
    assign c_d_awqos=4'b0;
    assign c_d_awregion=4'b0;
    assign c_d_arlock=1'b0;
    assign c_d_arqos=4'b0;
    assign c_d_arregion=4'b0;


    // Optional full I/D AXI clock boundary. The legacy mode has direct wires.
    generate if (CPU_ASYNC_CLOCK == 0) begin : g_cpu_sync
        assign cpu_irq=irq_controller_o; assign cpu_timer_irq=cpu_timer_intr_i | machine_timer_irq;
        if (CPU_SYNC_DRAIN_HALT == 0) begin : g_legacy
        assign async_cpu_reset=1'b0; assign async_loader_owns=1'b0; assign async_halt_ack=1'b0;
        assign i_awvalid=c_i_awvalid;
        assign i_awaddr=c_i_awaddr;
        assign i_awid=c_i_awid;
        assign i_awlen=c_i_awlen;
        assign i_awsize=c_i_awsize;
        assign i_awburst=c_i_awburst;
        assign i_awlock=c_i_awlock;
        assign i_awcache=c_i_awcache;
        assign i_awprot=c_i_awprot;
        assign i_awqos=c_i_awqos;
        assign i_awregion=c_i_awregion;
        assign i_wvalid=c_i_wvalid;
        assign i_wdata=c_i_wdata;
        assign i_wstrb=c_i_wstrb;
        assign i_wlast=c_i_wlast;
        assign i_arvalid=c_i_arvalid;
        assign i_araddr=c_i_araddr;
        assign i_arid=c_i_arid;
        assign i_arlen=c_i_arlen;
        assign i_arsize=c_i_arsize;
        assign i_arburst=c_i_arburst;
        assign i_arlock=c_i_arlock;
        assign i_arcache=c_i_arcache;
        assign i_arprot=c_i_arprot;
        assign i_arqos=c_i_arqos;
        assign i_arregion=c_i_arregion;
        assign i_bready=c_i_bready;
        assign i_rready=c_i_rready;
        assign c_i_awready=i_awready;
        assign c_i_wready=i_wready;
        assign c_i_arready=i_arready;
        assign c_i_bvalid=i_bvalid;
        assign c_i_bid=i_bid;
        assign c_i_bresp=i_bresp;
        assign c_i_rvalid=i_rvalid;
        assign c_i_rdata=i_rdata;
        assign c_i_rid=i_rid;
        assign c_i_rresp=i_rresp;
        assign c_i_rlast=i_rlast;
        assign d_awvalid=c_d_awvalid;
        assign d_awaddr=c_d_awaddr;
        assign d_awid=c_d_awid;
        assign d_awlen=c_d_awlen;
        assign d_awsize=c_d_awsize;
        assign d_awburst=c_d_awburst;
        assign d_awlock=c_d_awlock;
        assign d_awcache=c_d_awcache;
        assign d_awprot=c_d_awprot;
        assign d_awqos=c_d_awqos;
        assign d_awregion=c_d_awregion;
        assign d_wvalid=c_d_wvalid;
        assign d_wdata=c_d_wdata;
        assign d_wstrb=c_d_wstrb;
        assign d_wlast=c_d_wlast;
        assign d_arvalid=c_d_arvalid;
        assign d_araddr=c_d_araddr;
        assign d_arid=c_d_arid;
        assign d_arlen=c_d_arlen;
        assign d_arsize=c_d_arsize;
        assign d_arburst=c_d_arburst;
        assign d_arlock=c_d_arlock;
        assign d_arcache=c_d_arcache;
        assign d_arprot=c_d_arprot;
        assign d_arqos=c_d_arqos;
        assign d_arregion=c_d_arregion;
        assign d_bready=c_d_bready;
        assign d_rready=c_d_rready;
        assign c_d_awready=d_awready;
        assign c_d_wready=d_wready;
        assign c_d_arready=d_arready;
        assign c_d_bvalid=d_bvalid;
        assign c_d_bid=d_bid;
        assign c_d_bresp=d_bresp;
        assign c_d_rvalid=d_rvalid;
        assign c_d_rdata=d_rdata;
        assign c_d_rid=d_rid;
        assign c_d_rresp=d_rresp;
        assign c_d_rlast=d_rlast;
        end else begin : g_drain
        wire [1:0] s_active,m_active,s_idle,m_idle;
        wire [1:0] aw_allow,w_allow,ar_allow,w_partial;
        wire [1:0] aw_ready,w_ready,ar_ready;
        wire [15:0] aw_pending,wlast_pending;
        wire [1:0] source_error,fabric_error;
        cpu_axi_quiesce_ctrl #(.PORTS(2)) u_ctrl(
            .s_clk_i(cpu_clk_domain),.m_clk_i(clk_i),.common_rst_i(rst_i),
            .halt_request_m_i(loader_quiesce_request),.run_request_m_i(loader_run_request),
            .uart_idle_m_i(uart_phy_idle),
            .loader_idle_m_i(!loader_axi_busy && !loader_mem_en && !l_awvalid && !l_wvalid && !l_bvalid),
            .cdc_active_s_i(s_active),.cdc_idle_s_i(s_idle),
            .cdc_active_m_i(m_active),.cdc_idle_m_i(m_idle),
            .raw_awvalid_s_i({c_d_awvalid,c_i_awvalid}),
            .raw_wvalid_s_i({c_d_wvalid,c_i_wvalid}),
            .raw_arvalid_s_i({c_d_arvalid,c_i_arvalid}),
            .cdc_awready_s_i(aw_ready),.cdc_wready_s_i(w_ready),.cdc_arready_s_i(ar_ready),
            .aw_pending_s_i(aw_pending),.wlast_pending_s_i(wlast_pending),.wpartial_s_i(w_partial),
            .aw_allow_s_o(aw_allow),.w_allow_s_o(w_allow),.ar_allow_s_o(ar_allow),
            .cpu_reset_s_o(async_cpu_reset),.halt_ack_m_o(async_halt_ack),
            .loader_owns_m_o(async_loader_owns),
            .source_drained_s_o(),.source_stopped_s_o(),.source_running_s_o(),
            .protocol_error_s_o(),.source_state_o(),.fabric_state_o());
        assign c_i_awready=aw_ready[0] && aw_allow[0];
        assign c_i_wready=w_ready[0] && w_allow[0];
        assign c_i_arready=ar_ready[0] && ar_allow[0];
        axi32_sync_drain_port #(.REGISTER_READ_RESP(CPU_REGISTER_I_READ_RESP), .REGISTER_WRITE_RESP(CPU_REGISTER_I_WRITE_RESP)) u_i_port(
            .s_clk_i(cpu_clk_domain),.m_clk_i(clk_i),.common_rst_i(rst_i),
            .s_active_o(s_active[0]),.m_active_o(m_active[0]),
            .s_awvalid_i(c_i_awvalid && aw_allow[0]),
            .s_awaddr_i(c_i_awaddr),
            .s_awid_i(c_i_awid),
            .s_awlen_i(c_i_awlen),
            .s_awsize_i(c_i_awsize),
            .s_awburst_i(c_i_awburst),
            .s_awlock_i(c_i_awlock),
            .s_awcache_i(c_i_awcache),
            .s_awprot_i(c_i_awprot),
            .s_awqos_i(c_i_awqos),
            .s_awregion_i(c_i_awregion),
            .s_wvalid_i(c_i_wvalid && w_allow[0]),
            .s_wdata_i(c_i_wdata),
            .s_wstrb_i(c_i_wstrb),
            .s_wlast_i(c_i_wlast),
            .s_arvalid_i(c_i_arvalid && ar_allow[0]),
            .s_araddr_i(c_i_araddr),
            .s_arid_i(c_i_arid),
            .s_arlen_i(c_i_arlen),
            .s_arsize_i(c_i_arsize),
            .s_arburst_i(c_i_arburst),
            .s_arlock_i(c_i_arlock),
            .s_arcache_i(c_i_arcache),
            .s_arprot_i(c_i_arprot),
            .s_arqos_i(c_i_arqos),
            .s_arregion_i(c_i_arregion),
            .s_bready_i(c_i_bready),
            .s_rready_i(c_i_rready),
            .s_awready_o(aw_ready[0]),
            .s_wready_o(w_ready[0]),
            .s_arready_o(ar_ready[0]),
            .s_bvalid_o(c_i_bvalid),
            .s_bid_o(c_i_bid),
            .s_bresp_o(c_i_bresp),
            .s_rvalid_o(c_i_rvalid),
            .s_rdata_o(c_i_rdata),
            .s_rid_o(c_i_rid),
            .s_rresp_o(c_i_rresp),
            .s_rlast_o(c_i_rlast),
            .m_awvalid_o(i_awvalid),
            .m_awaddr_o(i_awaddr),
            .m_awid_o(i_awid),
            .m_awlen_o(i_awlen),
            .m_awsize_o(i_awsize),
            .m_awburst_o(i_awburst),
            .m_awlock_o(i_awlock),
            .m_awcache_o(i_awcache),
            .m_awprot_o(i_awprot),
            .m_awqos_o(i_awqos),
            .m_awregion_o(i_awregion),
            .m_wvalid_o(i_wvalid),
            .m_wdata_o(i_wdata),
            .m_wstrb_o(i_wstrb),
            .m_wlast_o(i_wlast),
            .m_arvalid_o(i_arvalid),
            .m_araddr_o(i_araddr),
            .m_arid_o(i_arid),
            .m_arlen_o(i_arlen),
            .m_arsize_o(i_arsize),
            .m_arburst_o(i_arburst),
            .m_arlock_o(i_arlock),
            .m_arcache_o(i_arcache),
            .m_arprot_o(i_arprot),
            .m_arqos_o(i_arqos),
            .m_arregion_o(i_arregion),
            .m_bready_o(i_bready),
            .m_rready_o(i_rready),
            .m_awready_i(i_awready),
            .m_wready_i(i_wready),
            .m_arready_i(i_arready),
            .m_bvalid_i(i_bvalid),
            .m_bid_i(i_bid),
            .m_bresp_i(i_bresp),
            .m_rvalid_i(i_rvalid),
            .m_rdata_i(i_rdata),
            .m_rid_i(i_rid),
            .m_rresp_i(i_rresp),
            .m_rlast_i(i_rlast),
            .s_idle_o(s_idle[0]),.m_idle_o(m_idle[0]),
            .s_write_outstanding_o(aw_pending[0+:8]),
            .s_write_data_outstanding_o(wlast_pending[0+:8]),
            .s_write_partial_o(w_partial[0]),
            .s_read_outstanding_o(),.m_write_outstanding_o(),.m_write_data_outstanding_o(),
            .m_read_outstanding_o(),.m_write_partial_o(),
            .s_protocol_error_o(source_error[0]),.m_protocol_error_o(fabric_error[0])
        );
        assign c_d_awready=aw_ready[1] && aw_allow[1];
        assign c_d_wready=w_ready[1] && w_allow[1];
        assign c_d_arready=ar_ready[1] && ar_allow[1];
        axi32_sync_drain_port #(.REGISTER_READ_RESP(CPU_REGISTER_D_READ_RESP), .REGISTER_WRITE_RESP(CPU_REGISTER_D_WRITE_RESP)) u_d_port(
            .s_clk_i(cpu_clk_domain),.m_clk_i(clk_i),.common_rst_i(rst_i),
            .s_active_o(s_active[1]),.m_active_o(m_active[1]),
            .s_awvalid_i(c_d_awvalid && aw_allow[1]),
            .s_awaddr_i(c_d_awaddr),
            .s_awid_i(c_d_awid),
            .s_awlen_i(c_d_awlen),
            .s_awsize_i(c_d_awsize),
            .s_awburst_i(c_d_awburst),
            .s_awlock_i(c_d_awlock),
            .s_awcache_i(c_d_awcache),
            .s_awprot_i(c_d_awprot),
            .s_awqos_i(c_d_awqos),
            .s_awregion_i(c_d_awregion),
            .s_wvalid_i(c_d_wvalid && w_allow[1]),
            .s_wdata_i(c_d_wdata),
            .s_wstrb_i(c_d_wstrb),
            .s_wlast_i(c_d_wlast),
            .s_arvalid_i(c_d_arvalid && ar_allow[1]),
            .s_araddr_i(c_d_araddr),
            .s_arid_i(c_d_arid),
            .s_arlen_i(c_d_arlen),
            .s_arsize_i(c_d_arsize),
            .s_arburst_i(c_d_arburst),
            .s_arlock_i(c_d_arlock),
            .s_arcache_i(c_d_arcache),
            .s_arprot_i(c_d_arprot),
            .s_arqos_i(c_d_arqos),
            .s_arregion_i(c_d_arregion),
            .s_bready_i(c_d_bready),
            .s_rready_i(c_d_rready),
            .s_awready_o(aw_ready[1]),
            .s_wready_o(w_ready[1]),
            .s_arready_o(ar_ready[1]),
            .s_bvalid_o(c_d_bvalid),
            .s_bid_o(c_d_bid),
            .s_bresp_o(c_d_bresp),
            .s_rvalid_o(c_d_rvalid),
            .s_rdata_o(c_d_rdata),
            .s_rid_o(c_d_rid),
            .s_rresp_o(c_d_rresp),
            .s_rlast_o(c_d_rlast),
            .m_awvalid_o(d_awvalid),
            .m_awaddr_o(d_awaddr),
            .m_awid_o(d_awid),
            .m_awlen_o(d_awlen),
            .m_awsize_o(d_awsize),
            .m_awburst_o(d_awburst),
            .m_awlock_o(d_awlock),
            .m_awcache_o(d_awcache),
            .m_awprot_o(d_awprot),
            .m_awqos_o(d_awqos),
            .m_awregion_o(d_awregion),
            .m_wvalid_o(d_wvalid),
            .m_wdata_o(d_wdata),
            .m_wstrb_o(d_wstrb),
            .m_wlast_o(d_wlast),
            .m_arvalid_o(d_arvalid),
            .m_araddr_o(d_araddr),
            .m_arid_o(d_arid),
            .m_arlen_o(d_arlen),
            .m_arsize_o(d_arsize),
            .m_arburst_o(d_arburst),
            .m_arlock_o(d_arlock),
            .m_arcache_o(d_arcache),
            .m_arprot_o(d_arprot),
            .m_arqos_o(d_arqos),
            .m_arregion_o(d_arregion),
            .m_bready_o(d_bready),
            .m_rready_o(d_rready),
            .m_awready_i(d_awready),
            .m_wready_i(d_wready),
            .m_arready_i(d_arready),
            .m_bvalid_i(d_bvalid),
            .m_bid_i(d_bid),
            .m_bresp_i(d_bresp),
            .m_rvalid_i(d_rvalid),
            .m_rdata_i(d_rdata),
            .m_rid_i(d_rid),
            .m_rresp_i(d_rresp),
            .m_rlast_i(d_rlast),
            .s_idle_o(s_idle[1]),.m_idle_o(m_idle[1]),
            .s_write_outstanding_o(aw_pending[8+:8]),
            .s_write_data_outstanding_o(wlast_pending[8+:8]),
            .s_write_partial_o(w_partial[1]),
            .s_read_outstanding_o(),.m_write_outstanding_o(),.m_write_data_outstanding_o(),
            .m_read_outstanding_o(),.m_write_partial_o(),
            .s_protocol_error_o(source_error[1]),.m_protocol_error_o(fabric_error[1])
        );
        end
    end else begin : g_cpu_async
        wire [1:0] s_active,m_active,s_idle,m_idle;
        wire [1:0] aw_allow,w_allow,ar_allow,w_partial;
        wire [1:0] aw_ready,w_ready,ar_ready;
        wire [15:0] aw_pending,wlast_pending;
        wire [1:0] source_error,fabric_error;
        (* PAP_ASYNC_REG = 1 *) reg irq_meta_q,irq_sync_q,timer_meta_q,timer_sync_q;
        always @(posedge cpu_clk_domain or posedge cpu_rst_i) begin
            if(cpu_rst_i) begin irq_meta_q<=0;irq_sync_q<=0;timer_meta_q<=0;timer_sync_q<=0;end
            else begin
                irq_meta_q<=irq_controller_o;irq_sync_q<=irq_meta_q;
                timer_meta_q<=cpu_timer_intr_i | machine_timer_irq;timer_sync_q<=timer_meta_q;
            end
        end
        assign cpu_irq=irq_sync_q; assign cpu_timer_irq=timer_sync_q;
        cpu_axi_quiesce_ctrl #(.PORTS(2)) u_ctrl(
            .s_clk_i(cpu_clk_domain),.m_clk_i(clk_i),.common_rst_i(rst_i),
            .halt_request_m_i(loader_quiesce_request),.run_request_m_i(loader_run_request),
            .uart_idle_m_i(uart_phy_idle),
            .loader_idle_m_i(!loader_axi_busy && !loader_mem_en && !l_awvalid && !l_wvalid && !l_bvalid),
            .cdc_active_s_i(s_active),.cdc_idle_s_i(s_idle),
            .cdc_active_m_i(m_active),.cdc_idle_m_i(m_idle),
            .raw_awvalid_s_i({c_d_awvalid,c_i_awvalid}),
            .raw_wvalid_s_i({c_d_wvalid,c_i_wvalid}),
            .raw_arvalid_s_i({c_d_arvalid,c_i_arvalid}),
            .cdc_awready_s_i(aw_ready),.cdc_wready_s_i(w_ready),.cdc_arready_s_i(ar_ready),
            .aw_pending_s_i(aw_pending),.wlast_pending_s_i(wlast_pending),.wpartial_s_i(w_partial),
            .aw_allow_s_o(aw_allow),.w_allow_s_o(w_allow),.ar_allow_s_o(ar_allow),
            .cpu_reset_s_o(async_cpu_reset),.halt_ack_m_o(async_halt_ack),
            .loader_owns_m_o(async_loader_owns),
            .source_drained_s_o(),.source_stopped_s_o(),.source_running_s_o(),
            .protocol_error_s_o(),.source_state_o(),.fabric_state_o());
        assign c_i_awready=aw_ready[0] && aw_allow[0];
        assign c_i_wready=w_ready[0] && w_allow[0];
        assign c_i_arready=ar_ready[0] && ar_allow[0];
        axi32_async_cdc #(.FIFO_ADDR_WIDTH(CPU_CDC_FIFO_ADDR_WIDTH)) u_i_cdc(
            .s_clk_i(cpu_clk_domain),.m_clk_i(clk_i),.common_rst_i(rst_i),
            .s_active_o(s_active[0]),.m_active_o(m_active[0]),
            .s_awvalid_i(c_i_awvalid && aw_allow[0]),
            .s_awaddr_i(c_i_awaddr),
            .s_awid_i(c_i_awid),
            .s_awlen_i(c_i_awlen),
            .s_awsize_i(c_i_awsize),
            .s_awburst_i(c_i_awburst),
            .s_awlock_i(c_i_awlock),
            .s_awcache_i(c_i_awcache),
            .s_awprot_i(c_i_awprot),
            .s_awqos_i(c_i_awqos),
            .s_awregion_i(c_i_awregion),
            .s_wvalid_i(c_i_wvalid && w_allow[0]),
            .s_wdata_i(c_i_wdata),
            .s_wstrb_i(c_i_wstrb),
            .s_wlast_i(c_i_wlast),
            .s_arvalid_i(c_i_arvalid && ar_allow[0]),
            .s_araddr_i(c_i_araddr),
            .s_arid_i(c_i_arid),
            .s_arlen_i(c_i_arlen),
            .s_arsize_i(c_i_arsize),
            .s_arburst_i(c_i_arburst),
            .s_arlock_i(c_i_arlock),
            .s_arcache_i(c_i_arcache),
            .s_arprot_i(c_i_arprot),
            .s_arqos_i(c_i_arqos),
            .s_arregion_i(c_i_arregion),
            .s_bready_i(c_i_bready),
            .s_rready_i(c_i_rready),
            .s_awready_o(aw_ready[0]),
            .s_wready_o(w_ready[0]),
            .s_arready_o(ar_ready[0]),
            .s_bvalid_o(c_i_bvalid),
            .s_bid_o(c_i_bid),
            .s_bresp_o(c_i_bresp),
            .s_rvalid_o(c_i_rvalid),
            .s_rdata_o(c_i_rdata),
            .s_rid_o(c_i_rid),
            .s_rresp_o(c_i_rresp),
            .s_rlast_o(c_i_rlast),
            .m_awvalid_o(i_awvalid),
            .m_awaddr_o(i_awaddr),
            .m_awid_o(i_awid),
            .m_awlen_o(i_awlen),
            .m_awsize_o(i_awsize),
            .m_awburst_o(i_awburst),
            .m_awlock_o(i_awlock),
            .m_awcache_o(i_awcache),
            .m_awprot_o(i_awprot),
            .m_awqos_o(i_awqos),
            .m_awregion_o(i_awregion),
            .m_wvalid_o(i_wvalid),
            .m_wdata_o(i_wdata),
            .m_wstrb_o(i_wstrb),
            .m_wlast_o(i_wlast),
            .m_arvalid_o(i_arvalid),
            .m_araddr_o(i_araddr),
            .m_arid_o(i_arid),
            .m_arlen_o(i_arlen),
            .m_arsize_o(i_arsize),
            .m_arburst_o(i_arburst),
            .m_arlock_o(i_arlock),
            .m_arcache_o(i_arcache),
            .m_arprot_o(i_arprot),
            .m_arqos_o(i_arqos),
            .m_arregion_o(i_arregion),
            .m_bready_o(i_bready),
            .m_rready_o(i_rready),
            .m_awready_i(i_awready),
            .m_wready_i(i_wready),
            .m_arready_i(i_arready),
            .m_bvalid_i(i_bvalid),
            .m_bid_i(i_bid),
            .m_bresp_i(i_bresp),
            .m_rvalid_i(i_rvalid),
            .m_rdata_i(i_rdata),
            .m_rid_i(i_rid),
            .m_rresp_i(i_rresp),
            .m_rlast_i(i_rlast),
            .s_idle_o(s_idle[0]),.m_idle_o(m_idle[0]),
            .s_write_outstanding_o(aw_pending[0+:8]),
            .s_write_data_outstanding_o(wlast_pending[0+:8]),
            .s_write_partial_o(w_partial[0]),
            .s_read_outstanding_o(),.m_write_outstanding_o(),.m_write_data_outstanding_o(),
            .m_read_outstanding_o(),.m_write_partial_o(),
            .s_protocol_error_o(source_error[0]),.m_protocol_error_o(fabric_error[0])
        );
        assign c_d_awready=aw_ready[1] && aw_allow[1];
        assign c_d_wready=w_ready[1] && w_allow[1];
        assign c_d_arready=ar_ready[1] && ar_allow[1];
        axi32_async_cdc #(.FIFO_ADDR_WIDTH(CPU_CDC_FIFO_ADDR_WIDTH)) u_d_cdc(
            .s_clk_i(cpu_clk_domain),.m_clk_i(clk_i),.common_rst_i(rst_i),
            .s_active_o(s_active[1]),.m_active_o(m_active[1]),
            .s_awvalid_i(c_d_awvalid && aw_allow[1]),
            .s_awaddr_i(c_d_awaddr),
            .s_awid_i(c_d_awid),
            .s_awlen_i(c_d_awlen),
            .s_awsize_i(c_d_awsize),
            .s_awburst_i(c_d_awburst),
            .s_awlock_i(c_d_awlock),
            .s_awcache_i(c_d_awcache),
            .s_awprot_i(c_d_awprot),
            .s_awqos_i(c_d_awqos),
            .s_awregion_i(c_d_awregion),
            .s_wvalid_i(c_d_wvalid && w_allow[1]),
            .s_wdata_i(c_d_wdata),
            .s_wstrb_i(c_d_wstrb),
            .s_wlast_i(c_d_wlast),
            .s_arvalid_i(c_d_arvalid && ar_allow[1]),
            .s_araddr_i(c_d_araddr),
            .s_arid_i(c_d_arid),
            .s_arlen_i(c_d_arlen),
            .s_arsize_i(c_d_arsize),
            .s_arburst_i(c_d_arburst),
            .s_arlock_i(c_d_arlock),
            .s_arcache_i(c_d_arcache),
            .s_arprot_i(c_d_arprot),
            .s_arqos_i(c_d_arqos),
            .s_arregion_i(c_d_arregion),
            .s_bready_i(c_d_bready),
            .s_rready_i(c_d_rready),
            .s_awready_o(aw_ready[1]),
            .s_wready_o(w_ready[1]),
            .s_arready_o(ar_ready[1]),
            .s_bvalid_o(c_d_bvalid),
            .s_bid_o(c_d_bid),
            .s_bresp_o(c_d_bresp),
            .s_rvalid_o(c_d_rvalid),
            .s_rdata_o(c_d_rdata),
            .s_rid_o(c_d_rid),
            .s_rresp_o(c_d_rresp),
            .s_rlast_o(c_d_rlast),
            .m_awvalid_o(d_awvalid),
            .m_awaddr_o(d_awaddr),
            .m_awid_o(d_awid),
            .m_awlen_o(d_awlen),
            .m_awsize_o(d_awsize),
            .m_awburst_o(d_awburst),
            .m_awlock_o(d_awlock),
            .m_awcache_o(d_awcache),
            .m_awprot_o(d_awprot),
            .m_awqos_o(d_awqos),
            .m_awregion_o(d_awregion),
            .m_wvalid_o(d_wvalid),
            .m_wdata_o(d_wdata),
            .m_wstrb_o(d_wstrb),
            .m_wlast_o(d_wlast),
            .m_arvalid_o(d_arvalid),
            .m_araddr_o(d_araddr),
            .m_arid_o(d_arid),
            .m_arlen_o(d_arlen),
            .m_arsize_o(d_arsize),
            .m_arburst_o(d_arburst),
            .m_arlock_o(d_arlock),
            .m_arcache_o(d_arcache),
            .m_arprot_o(d_arprot),
            .m_arqos_o(d_arqos),
            .m_arregion_o(d_arregion),
            .m_bready_o(d_bready),
            .m_rready_o(d_rready),
            .m_awready_i(d_awready),
            .m_wready_i(d_wready),
            .m_arready_i(d_arready),
            .m_bvalid_i(d_bvalid),
            .m_bid_i(d_bid),
            .m_bresp_i(d_bresp),
            .m_rvalid_i(d_rvalid),
            .m_rdata_i(d_rdata),
            .m_rid_i(d_rid),
            .m_rresp_i(d_rresp),
            .m_rlast_i(d_rlast),
            .s_idle_o(s_idle[1]),.m_idle_o(m_idle[1]),
            .s_write_outstanding_o(aw_pending[8+:8]),
            .s_write_data_outstanding_o(wlast_pending[8+:8]),
            .s_write_partial_o(w_partial[1]),
            .s_read_outstanding_o(),.m_write_outstanding_o(),.m_write_data_outstanding_o(),
            .m_read_outstanding_o(),.m_write_partial_o(),
            .s_protocol_error_o(source_error[1]),.m_protocol_error_o(fabric_error[1])
        );
    end endgenerate

    // Unified private L2.  The i/d nets above are the post-CDC CPU-facing
    // AXI ports; the l2_m_* nets below are the only requests that reach the
    // existing instruction/data storage endpoints.  This keeps the loader
    // and all non-cacheable traffic on their original fabric paths while line
    // fills and writebacks share one 64 KiB cache.
    l2_axi_unified #(
        .CACHE_MIN(CPU_CACHE_ADDR_MIN), .CACHE_MAX(CPU_CACHE_ADDR_MAX),
        .CACHE_DMA_ENABLE(CPU_CACHE_DMA_ENABLE), .CHECK_EXECUTE(CPU_CHECK_EXECUTE),
        .L2_SET_BITS(10)
    ) u_l2_unified (
        .clk_i(clk_i), .rst_i(rst_i),
        .s_i_awvalid_i(i_awvalid), .s_i_awready_o(i_awready), .s_i_awaddr_i(i_awaddr),
        .s_i_awid_i(i_awid), .s_i_awlen_i(i_awlen), .s_i_awsize_i(i_awsize),
        .s_i_awburst_i(i_awburst), .s_i_awlock_i(i_awlock), .s_i_awcache_i(i_awcache),
        .s_i_awprot_i(i_awprot), .s_i_awqos_i(i_awqos), .s_i_awregion_i(i_awregion),
        .s_i_wvalid_i(i_wvalid), .s_i_wready_o(i_wready), .s_i_wdata_i(i_wdata),
        .s_i_wstrb_i(i_wstrb), .s_i_wlast_i(i_wlast), .s_i_bvalid_o(i_bvalid),
        .s_i_bready_i(i_bready), .s_i_bresp_o(i_bresp), .s_i_bid_o(i_bid),
        .s_i_arvalid_i(i_arvalid), .s_i_arready_o(i_arready), .s_i_araddr_i(i_araddr),
        .s_i_arid_i(i_arid), .s_i_arlen_i(i_arlen), .s_i_arsize_i(i_arsize),
        .s_i_arburst_i(i_arburst), .s_i_arlock_i(i_arlock), .s_i_arcache_i(i_arcache),
        .s_i_arprot_i(i_arprot), .s_i_arqos_i(i_arqos), .s_i_arregion_i(i_arregion),
        .s_i_rvalid_o(i_rvalid), .s_i_rready_i(i_rready), .s_i_rdata_o(i_rdata),
        .s_i_rresp_o(i_rresp), .s_i_rid_o(i_rid), .s_i_rlast_o(i_rlast),
        .s_d_awvalid_i(d_awvalid), .s_d_awready_o(d_awready), .s_d_awaddr_i(d_awaddr),
        .s_d_awid_i(d_awid), .s_d_awlen_i(d_awlen), .s_d_awsize_i(d_awsize),
        .s_d_awburst_i(d_awburst), .s_d_awlock_i(d_awlock), .s_d_awcache_i(d_awcache),
        .s_d_awprot_i(d_awprot), .s_d_awqos_i(d_awqos), .s_d_awregion_i(d_awregion),
        .s_d_wvalid_i(d_wvalid), .s_d_wready_o(d_wready), .s_d_wdata_i(d_wdata),
        .s_d_wstrb_i(d_wstrb), .s_d_wlast_i(d_wlast), .s_d_bvalid_o(d_bvalid),
        .s_d_bready_i(d_bready), .s_d_bresp_o(d_bresp), .s_d_bid_o(d_bid),
        .s_d_arvalid_i(d_arvalid), .s_d_arready_o(d_arready), .s_d_araddr_i(d_araddr),
        .s_d_arid_i(d_arid), .s_d_arlen_i(d_arlen), .s_d_arsize_i(d_arsize),
        .s_d_arburst_i(d_arburst), .s_d_arlock_i(d_arlock), .s_d_arcache_i(d_arcache),
        .s_d_arprot_i(d_arprot), .s_d_arqos_i(d_arqos), .s_d_arregion_i(d_arregion),
        .s_d_rvalid_o(d_rvalid), .s_d_rready_i(d_rready), .s_d_rdata_o(d_rdata),
        .s_d_rresp_o(d_rresp), .s_d_rid_o(d_rid), .s_d_rlast_o(d_rlast),
        .m_i_awvalid_o(l2_m_i_awvalid), .m_i_awready_i(l2_m_i_awready), .m_i_awaddr_o(l2_m_i_awaddr),
        .m_i_awid_o(l2_m_i_awid), .m_i_awlen_o(l2_m_i_awlen), .m_i_awsize_o(l2_m_i_awsize),
        .m_i_awburst_o(l2_m_i_awburst), .m_i_awlock_o(l2_m_i_awlock), .m_i_awcache_o(l2_m_i_awcache),
        .m_i_awprot_o(l2_m_i_awprot), .m_i_awqos_o(l2_m_i_awqos), .m_i_awregion_o(l2_m_i_awregion),
        .m_i_wvalid_o(l2_m_i_wvalid), .m_i_wready_i(l2_m_i_wready), .m_i_wdata_o(l2_m_i_wdata),
        .m_i_wstrb_o(l2_m_i_wstrb), .m_i_wlast_o(l2_m_i_wlast), .m_i_bvalid_i(l2_m_i_bvalid),
        .m_i_bready_o(l2_m_i_bready), .m_i_bresp_i(l2_m_i_bresp), .m_i_bid_i(l2_m_i_bid),
        .m_i_arvalid_o(l2_m_i_arvalid), .m_i_arready_i(l2_m_i_arready), .m_i_araddr_o(l2_m_i_araddr),
        .m_i_arid_o(l2_m_i_arid), .m_i_arlen_o(l2_m_i_arlen), .m_i_arsize_o(l2_m_i_arsize),
        .m_i_arburst_o(l2_m_i_arburst), .m_i_arlock_o(l2_m_i_arlock), .m_i_arcache_o(l2_m_i_arcache),
        .m_i_arprot_o(l2_m_i_arprot), .m_i_arqos_o(l2_m_i_arqos), .m_i_arregion_o(l2_m_i_arregion),
        .m_i_rvalid_i(l2_m_i_rvalid), .m_i_rready_o(l2_m_i_rready), .m_i_rdata_i(l2_m_i_rdata),
        .m_i_rresp_i(l2_m_i_rresp), .m_i_rid_i(l2_m_i_rid), .m_i_rlast_i(l2_m_i_rlast),
        .m_d_awvalid_o(l2_m_d_awvalid), .m_d_awready_i(l2_m_d_awready), .m_d_awaddr_o(l2_m_d_awaddr),
        .m_d_awid_o(l2_m_d_awid), .m_d_awlen_o(l2_m_d_awlen), .m_d_awsize_o(l2_m_d_awsize),
        .m_d_awburst_o(l2_m_d_awburst), .m_d_awlock_o(l2_m_d_awlock), .m_d_awcache_o(l2_m_d_awcache),
        .m_d_awprot_o(l2_m_d_awprot), .m_d_awqos_o(l2_m_d_awqos), .m_d_awregion_o(l2_m_d_awregion),
        .m_d_wvalid_o(l2_m_d_wvalid), .m_d_wready_i(l2_m_d_wready), .m_d_wdata_o(l2_m_d_wdata),
        .m_d_wstrb_o(l2_m_d_wstrb), .m_d_wlast_o(l2_m_d_wlast), .m_d_bvalid_i(l2_m_d_bvalid),
        .m_d_bready_o(l2_m_d_bready), .m_d_bresp_i(l2_m_d_bresp), .m_d_bid_i(l2_m_d_bid),
        .m_d_arvalid_o(l2_m_d_arvalid), .m_d_arready_i(l2_m_d_arready), .m_d_araddr_o(l2_m_d_araddr),
        .m_d_arid_o(l2_m_d_arid), .m_d_arlen_o(l2_m_d_arlen), .m_d_arsize_o(l2_m_d_arsize),
        .m_d_arburst_o(l2_m_d_arburst), .m_d_arlock_o(l2_m_d_arlock), .m_d_arcache_o(l2_m_d_arcache),
        .m_d_arprot_o(l2_m_d_arprot), .m_d_arqos_o(l2_m_d_arqos), .m_d_arregion_o(l2_m_d_arregion),
        .m_d_rvalid_i(l2_m_d_rvalid), .m_d_rready_o(l2_m_d_rready), .m_d_rdata_i(l2_m_d_rdata),
        .m_d_rresp_i(l2_m_d_rresp), .m_d_rid_i(l2_m_d_rid), .m_d_rlast_i(l2_m_d_rlast),
        .maint_valid_i(l2_maint_valid), .maint_ready_o(l2_maint_ready),
        .maint_cmd_i(l2_maint_cmd), .maint_addr_i(l2_maint_addr),
        .maint_done_o(l2_maint_done), .maint_error_o(l2_maint_error)
    );

    // A running CPU may be in an I-cache or D-cache transaction when BREAK
    // arrives.  The loader waits for all visible AXI channels and the UART
    // transmitter to become idle before asserting cpu_rst_i.
    assign cpu_bus_idle = !(i_awvalid || i_wvalid || i_bvalid || i_arvalid || i_rvalid ||
                            d_awvalid || d_wvalid || d_bvalid || d_arvalid || d_rvalid);
    soc_uart_rx_phy #(
        .CLOCK_HZ(UART_CLOCK_HZ), .BAUD_RATE(UART_BAUD_RATE)
    ) u_uart_rx (
        .clk(clk_i), .resetn(!rst_i), .rx_i(uart_rxd_i),
        .valid_o(uart_rx_valid), .data_o(uart_rx_data),
        .framing_error_o(uart_rx_error), .break_o(uart_break)
    );

    soc_uart_remote_entry #(
        .INTERBYTE_TIMEOUT_CYCLES(UART_CLOCK_HZ/100),
        .ARM_TIMEOUT_CYCLES(UART_CLOCK_HZ/10)
    ) u_uart_remote_entry (
        .clk(clk_i), .resetn(!rst_i), .enable_i(!uart_loader_active),
        .break_i(uart_break), .rx_valid_i(uart_rx_valid),
        .rx_data_i(uart_rx_data), .rx_error_i(uart_rx_error),
        .request_o(loader_entry_request),
        .suppress_app_rx_o(uart_remote_suppress)
    );

    soc_uart_loader #(
        .FRAME_TIMEOUT_CYCLES(UART_CLOCK_HZ/10),
        .LOCAL_ADDR_WIDTH(16), .LOCAL_LIMIT_ADDR(32'h0001_0000)
    ) u_uart_loader (
        .clk(clk_i), .resetn(!rst_i), .boot_hold_i(1'b0),
        .entry_request_i(loader_entry_request),
        .entry_ack_i(loader_entry_request),
        .cpu_bus_idle_i(CPU_DRAIN_HALT ? async_halt_ack : (cpu_bus_idle && uart_phy_idle)),
        .rx_valid_i(uart_rx_valid), .rx_data_i(uart_rx_data),
        .rx_error_i(uart_rx_error), .tx_valid_o(loader_tx_valid),
        .tx_data_o(loader_tx_data), .tx_ready_i(loader_tx_ready),
        .loader_ready_i(loader_mem_ready), .loader_error_i(loader_mem_error),
        .loader_en_o(loader_mem_en), .loader_we_o(loader_mem_we),
        .loader_addr_o(loader_mem_addr), .loader_wdata_o(loader_mem_wdata),
        .quiesce_request_o(loader_quiesce_request), .run_request_o(loader_run_request),
        .cpu_run_o(loader_cpu_run), .loader_active_o(uart_loader_active),
        .bytes_written_o(loader_bytes_written), .last_status_o(loader_status)
    );

    axi32_loader_write_adapter #(.ADDR_WIDTH(14)) u_loader_axi_write (
        .clk_i(clk_i), .rst_i(rst_i),
        .loader_valid_i(loader_mem_en), .loader_ready_o(loader_mem_ready),
        .loader_we_i(loader_mem_we), .loader_addr_i(loader_mem_addr),
        .loader_wdata_i(loader_mem_wdata), .busy_o(loader_axi_busy),
        .awvalid_o(l_awvalid), .awready_i(l_awready), .awaddr_o(l_awaddr),
        .awid_o(l_awid), .awlen_o(l_awlen), .awsize_o(l_awsize),
        .awburst_o(l_awburst), .awlock_o(l_awlock), .awcache_o(l_awcache),
        .awprot_o(l_awprot), .awqos_o(l_awqos), .awregion_o(l_awregion),
        .wvalid_o(l_wvalid), .wready_i(l_wready), .wdata_o(l_wdata),
        .wstrb_o(l_wstrb), .wlast_o(l_wlast), .bvalid_i(l_bvalid),
        .bready_o(l_bready), .bresp_i(l_bresp), .bid_i(l_bid),
        .error_o(loader_mem_error)
    );

    // Select the loader for the complete AW/W/B lifetime of a download
    // session.  Read channels remain CPU-owned; the CPU is reset during this
    // interval, therefore it cannot issue an overlapping D read.
    assign fabric_awvalid = loader_route ? l_awvalid : l2_m_d_awvalid;
    assign fabric_awaddr  = loader_route ? l_awaddr  : l2_m_d_awaddr;
    assign fabric_awid    = loader_route ? l_awid    : l2_m_d_awid;
    assign fabric_awlen   = loader_route ? l_awlen   : l2_m_d_awlen;
    assign fabric_awsize  = loader_route ? l_awsize  : l2_m_d_awsize;
    assign fabric_awburst = loader_route ? l_awburst : l2_m_d_awburst;
    assign fabric_awlock  = loader_route ? l_awlock  : l2_m_d_awlock;
    assign fabric_awcache = loader_route ? l_awcache : l2_m_d_awcache;
    assign fabric_awprot  = loader_route ? l_awprot  : l2_m_d_awprot;
    assign fabric_awqos   = loader_route ? l_awqos   : l2_m_d_awqos;
    assign fabric_awregion= loader_route ? l_awregion: l2_m_d_awregion;
    assign fabric_wvalid  = loader_route ? l_wvalid  : l2_m_d_wvalid;
    assign fabric_wdata   = loader_route ? l_wdata   : l2_m_d_wdata;
    assign fabric_wstrb   = loader_route ? l_wstrb   : l2_m_d_wstrb;
    assign fabric_wlast   = loader_route ? l_wlast   : l2_m_d_wlast;
    assign l_awready = loader_route && fabric_awready;
    assign l_wready  = loader_route && fabric_wready;
    assign l2_m_d_awready = !loader_route && fabric_awready;
    assign l2_m_d_wready  = !loader_route && fabric_wready;
    assign l2_m_d_bvalid  = !loader_route && fabric_bvalid;
    assign l2_m_d_bresp   = fabric_bresp;
    assign l2_m_d_bid     = fabric_bid;
    assign l_bvalid  = loader_route && fabric_bvalid;
    // Forward the selected fabric response to the loader adapter as well.
    // Leaving these wires undriven makes the adapter see X/zero BID/BRESP,
    // which can turn a perfectly completed AXI write into a spurious NAK.
    assign l_bresp   = fabric_bresp;
    assign l_bid     = fabric_bid;
    assign fabric_bready = loader_route ? l_bready : l2_m_d_bready;

    assign uart_loader_owns_tx = loader_route;

    soc_uart_tx_arbiter #(
        .CLOCK_HZ(UART_CLOCK_HZ), .BAUD_RATE(UART_BAUD_RATE)
    ) u_uart_tx_arbiter (
        .clk(clk_i), .resetn(!rst_i),
        .loader_owns_i(uart_loader_owns_tx),
        .loader_valid_i(loader_tx_valid), .loader_data_i(loader_tx_data),
        .loader_ready_o(loader_tx_ready), .cpu_valid_i(app_tx_valid),
        .cpu_data_i(app_tx_data), .cpu_ready_o(app_tx_ready),
        .idle_o(uart_phy_idle), .tx_o(uart_txd_o)
    );

    soc_peripheral_subsystem #(
        .ENABLE_NPU(ENABLE_NPU),
        .SD_CLOCK_HZ(SD_CLOCK_HZ), .SD_DATA_CLK_HZ(SD_DATA_CLK_HZ), .SD_IO_PIPELINE(SD_IO_PIPELINE)
    ) u_peripherals (
        .l2_maint_valid_o(l2_maint_valid),.l2_maint_ready_i(l2_maint_ready),
        .l2_maint_cmd_o(l2_maint_cmd),.l2_maint_addr_o(l2_maint_addr),
        .l2_maint_done_i(l2_maint_done),.l2_maint_error_i(l2_maint_error),
        .npu_wr_valid_o(npu_wr_valid_o),
        .npu_wr_ready_i(npu_wr_ready_i),
        .npu_wr_addr_o(npu_wr_addr_o),
        .npu_wr_data_o(npu_wr_data_o),
        .npu_wr_rsp_valid_i(npu_wr_rsp_valid_i),
        .npu_wr_rsp_ready_o(npu_wr_rsp_ready_o),
        .npu_rd_valid_o(npu_rd_valid_o),
        .npu_rd_ready_i(npu_rd_ready_i),
        .npu_rd_addr_o(npu_rd_addr_o),
        .npu_rd_data_i(npu_rd_data_i),
        .npu_rd_rsp_valid_i(npu_rd_rsp_valid_i),
        .npu_rd_rsp_ready_o(npu_rd_rsp_ready_o),
        .clk_i(clk_i), .rst_i(PERIPHERAL_RESET_SEPARATE ? peripheral_rst_i : rst_i),
        .s_awvalid_i(p_awvalid), .s_awready_o(p_awready), .s_awaddr_i(p_awaddr),
        .s_awid_i(p_awid), .s_awlen_i(p_awlen), .s_awsize_i(p_awsize),
        .s_awburst_i(p_awburst), .s_awlock_i(p_awlock), .s_awcache_i(p_awcache),
        .s_awprot_i(p_awprot), .s_awqos_i(p_awqos), .s_awregion_i(p_awregion),
        .s_wvalid_i(p_wvalid), .s_wready_o(p_wready), .s_wdata_i(p_wdata),
        .s_wstrb_i(p_wstrb), .s_wlast_i(p_wlast), .s_bvalid_o(p_bvalid),
        .s_bready_i(p_bready), .s_bresp_o(p_bresp), .s_bid_o(p_bid),
        .s_arvalid_i(p_arvalid), .s_arready_o(p_arready), .s_araddr_i(p_araddr),
        .s_arid_i(p_arid), .s_arlen_i(p_arlen), .s_arsize_i(p_arsize),
        .s_arburst_i(p_arburst), .s_arlock_i(p_arlock), .s_arcache_i(p_arcache),
        .s_arprot_i(p_arprot), .s_arqos_i(p_arqos), .s_arregion_i(p_arregion),
        .s_rvalid_o(p_rvalid), .s_rready_i(p_rready), .s_rdata_o(p_rdata),
        .s_rresp_o(p_rresp), .s_rid_o(p_rid), .s_rlast_o(p_rlast),
        .uart_rxd_i(uart_rxd_i), .uart_txd_o(), .uart_tx_ready_i(app_tx_ready),
        .uart_tx_valid_o(app_tx_valid), .uart_tx_data_o(app_tx_data),
        .uart_tx_block_i(uart_loader_owns_tx),
        .uart_rx_flush_i(uart_loader_owns_tx || uart_remote_suppress),
        .uart_rx_valid_i(app_rx_valid), .uart_rx_data_i(app_rx_data),
        .uart_rx_irq_o(uart_rx_irq),
        .sd_clk_o(sdclk_o), .sd_cmd_io(sdcmd_io), .sd_dat_io(sddat_io),
         .sd_card_detect_i(1'b1), .sd_card_stat_o(), .sd_card_type_o(),
         .sd_busy_o(), .sd_done_o(), .sd_error_o(),
         .sd_dma_addr_base_o(dma_w2_addr_base_o),
         .sd_dma_filesize_o(dma_w2_filesize_o),
         .sd_dma_write_start_o(dma_w2_write_start_o),
         .sd_dma_tvalid_o(dma_w2_tvalid_o), .sd_dma_tready_i(dma_w2_tready_i),
         .sd_dma_tdata_o(dma_w2_tdata_o), .sd_dma_tstrb_o(dma_w2_tstrb_o),
          .sd_dma_done_i(dma_w2_done_i), .sd_dma_error_i(dma_w2_error_i),
         .led_value_o(led_bus_value_o), .led_override_o(led_bus_override_o)
         ,.lcd_blk_o(lcd_blk_o), .lcd_res_o(lcd_res_o), .lcd_cs_o(lcd_cs_o)
         ,.lcd_dc_o(lcd_dc_o), .lcd_wr_o(lcd_wr_o), .lcd_rd_o(lcd_rd_o)
         ,.lcd_d_o(lcd_d_o), .lcd_cres_o(lcd_cres_o), .lcd_cint_o(lcd_cint_o)
         ,.lcd_cint_oe_o(lcd_cint_oe_o), .lcd_cscl_o(lcd_cscl_o)
         ,.lcd_csda_o(lcd_csda_o), .lcd_d_i(lcd_d_i)
         ,.irq_pending_i(irq_pending), .irq_clear_o(irq_clear), .irq_eoi_o(irq_eoi)
         ,.touch_irq_enable_o(touch_irq_enable), .touch_irq_mode_o(touch_irq_mode)
         ,.touch_irq_sample_i(touch_irq_sample), .touch_irq_ready_i(touch_irq_ready)
         ,.timer_time_i(d2el_time), .timer_irq_o(machine_timer_irq)
    );

    // The matrix is D-only.  The I AXI path above connects directly to
    // Imemory_subsystem, which owns Boot-I and DMA-R3 routing.
    wire mx_awvalid, mx_awready; wire [31:0] mx_awaddr; wire [3:0] mx_awid;
    wire [7:0] mx_awlen; wire [2:0] mx_awsize; wire [1:0] mx_awburst;
    wire mx_awlock; wire [3:0] mx_awcache; wire [2:0] mx_awprot;
    wire [3:0] mx_awqos, mx_awregion; wire mx_wvalid, mx_wready;
    wire [31:0] mx_wdata; wire [3:0] mx_wstrb; wire mx_wlast;
    wire mx_bvalid, mx_bready; wire [1:0] mx_bresp; wire [3:0] mx_bid;
    wire mx_arvalid, mx_arready; wire [31:0] mx_araddr; wire [3:0] mx_arid;
    wire [7:0] mx_arlen; wire [2:0] mx_arsize; wire [1:0] mx_arburst;
    wire mx_arlock; wire [3:0] mx_arcache; wire [2:0] mx_arprot;
    wire [3:0] mx_arqos, mx_arregion; wire mx_rvalid, mx_rready;
    wire [31:0] mx_rdata; wire [1:0] mx_rresp; wire [3:0] mx_rid; wire mx_rlast;
    soc_interconnect u_soc_interconnect (
        .clk_i(clk_i), .rst_i(rst_i),
        .cpu_d_awvalid_i(fabric_awvalid), .cpu_d_awready_o(fabric_awready),
        .cpu_d_awaddr_i(fabric_awaddr), .cpu_d_awid_i(fabric_awid), .cpu_d_awlen_i(fabric_awlen),
        .cpu_d_awsize_i(fabric_awsize), .cpu_d_awburst_i(fabric_awburst),
        .cpu_d_awlock_i(fabric_awlock), .cpu_d_awcache_i(fabric_awcache),
        .cpu_d_awprot_i(fabric_awprot), .cpu_d_awqos_i(fabric_awqos),
        .cpu_d_awregion_i(fabric_awregion), .cpu_d_wvalid_i(fabric_wvalid),
        .cpu_d_wready_o(fabric_wready), .cpu_d_wdata_i(fabric_wdata),
        .cpu_d_wstrb_i(fabric_wstrb), .cpu_d_wlast_i(fabric_wlast),
        .cpu_d_bvalid_o(fabric_bvalid), .cpu_d_bready_i(fabric_bready),
        .cpu_d_bresp_o(fabric_bresp), .cpu_d_bid_o(fabric_bid),
        .cpu_d_arvalid_i(l2_m_d_arvalid), .cpu_d_arready_o(l2_m_d_arready),
        .cpu_d_araddr_i(l2_m_d_araddr), .cpu_d_arid_i(l2_m_d_arid), .cpu_d_arlen_i(l2_m_d_arlen),
        .cpu_d_arsize_i(l2_m_d_arsize), .cpu_d_arburst_i(l2_m_d_arburst),
        .cpu_d_arlock_i(l2_m_d_arlock), .cpu_d_arcache_i(l2_m_d_arcache),
        .cpu_d_arprot_i(l2_m_d_arprot), .cpu_d_arqos_i(l2_m_d_arqos),
        .cpu_d_arregion_i(l2_m_d_arregion), .cpu_d_rvalid_o(l2_m_d_rvalid),
        .cpu_d_rready_i(l2_m_d_rready), .cpu_d_rdata_o(l2_m_d_rdata),
        .cpu_d_rresp_o(l2_m_d_rresp), .cpu_d_rid_o(l2_m_d_rid), .cpu_d_rlast_o(l2_m_d_rlast),
        .mem_axi_awvalid_o(mx_awvalid), .mem_axi_awready_i(mx_awready),
        .mem_axi_awaddr_o(mx_awaddr), .mem_axi_awid_o(mx_awid),
        .mem_axi_awlen_o(mx_awlen), .mem_axi_awsize_o(mx_awsize),
        .mem_axi_awburst_o(mx_awburst), .mem_axi_awlock_o(mx_awlock),
        .mem_axi_awcache_o(mx_awcache), .mem_axi_awprot_o(mx_awprot),
        .mem_axi_awqos_o(mx_awqos), .mem_axi_awregion_o(mx_awregion),
        .mem_axi_wvalid_o(mx_wvalid), .mem_axi_wready_i(mx_wready),
        .mem_axi_wdata_o(mx_wdata), .mem_axi_wstrb_o(mx_wstrb),
        .mem_axi_wlast_o(mx_wlast), .mem_axi_bvalid_i(mx_bvalid),
        .mem_axi_bready_o(mx_bready), .mem_axi_bresp_i(mx_bresp),
        .mem_axi_bid_i(mx_bid), .mem_axi_arvalid_o(mx_arvalid),
        .mem_axi_arready_i(mx_arready), .mem_axi_araddr_o(mx_araddr),
        .mem_axi_arid_o(mx_arid), .mem_axi_arlen_o(mx_arlen),
        .mem_axi_arsize_o(mx_arsize), .mem_axi_arburst_o(mx_arburst),
        .mem_axi_arlock_o(mx_arlock), .mem_axi_arcache_o(mx_arcache),
        .mem_axi_arprot_o(mx_arprot), .mem_axi_arqos_o(mx_arqos),
        .mem_axi_arregion_o(mx_arregion), .mem_axi_rvalid_i(mx_rvalid),
        .mem_axi_rready_o(mx_rready), .mem_axi_rdata_i(mx_rdata),
        .mem_axi_rresp_i(mx_rresp), .mem_axi_rid_i(mx_rid), .mem_axi_rlast_i(mx_rlast),
        .periph_axi_awvalid_o(p_awvalid), .periph_axi_awready_i(p_awready),
        .periph_axi_awaddr_o(p_awaddr), .periph_axi_awid_o(p_awid),
        .periph_axi_awlen_o(p_awlen), .periph_axi_awsize_o(p_awsize),
        .periph_axi_awburst_o(p_awburst), .periph_axi_awlock_o(p_awlock),
        .periph_axi_awcache_o(p_awcache), .periph_axi_awprot_o(p_awprot),
        .periph_axi_awqos_o(p_awqos), .periph_axi_awregion_o(p_awregion),
        .periph_axi_wvalid_o(p_wvalid), .periph_axi_wready_i(p_wready),
        .periph_axi_wdata_o(p_wdata), .periph_axi_wstrb_o(p_wstrb),
        .periph_axi_wlast_o(p_wlast), .periph_axi_bvalid_i(p_bvalid),
        .periph_axi_bready_o(p_bready), .periph_axi_bresp_i(p_bresp),
        .periph_axi_bid_i(p_bid), .periph_axi_arvalid_o(p_arvalid),
        .periph_axi_arready_i(p_arready), .periph_axi_araddr_o(p_araddr),
        .periph_axi_arid_o(p_arid), .periph_axi_arlen_o(p_arlen),
        .periph_axi_arsize_o(p_arsize), .periph_axi_arburst_o(p_arburst),
        .periph_axi_arlock_o(p_arlock), .periph_axi_arcache_o(p_arcache),
        .periph_axi_arprot_o(p_arprot), .periph_axi_arqos_o(p_arqos),
        .periph_axi_arregion_o(p_arregion), .periph_axi_rvalid_i(p_rvalid),
        .periph_axi_rready_o(p_rready), .periph_axi_rdata_i(p_rdata),
        .periph_axi_rresp_i(p_rresp), .periph_axi_rid_i(p_rid),
        .periph_axi_rlast_i(p_rlast)
    );

    // Shared Boot SRAM request wires. Both endpoints address the same mem[].
    wire ib_arvalid, ib_arready; wire [31:0] ib_araddr; wire [3:0] ib_arid;
    wire [7:0] ib_arlen; wire [2:0] ib_arsize; wire [1:0] ib_arburst;
    wire ib_rvalid, ib_rready; wire [31:0] ib_rdata; wire [1:0] ib_rresp;
    wire [3:0] ib_rid; wire ib_rlast;
    wire bda_awvalid, bda_awready; wire [31:0] bda_awaddr; wire [3:0] bda_awid;
    wire [7:0] bda_awlen; wire [2:0] bda_awsize; wire [1:0] bda_awburst;
    wire bda_wvalid, bda_wready; wire [31:0] bda_wdata; wire [3:0] bda_wstrb;
    wire bda_wlast, bda_bvalid, bda_bready; wire [1:0] bda_bresp; wire [3:0] bda_bid;
    wire bda_arvalid, bda_arready; wire [31:0] bda_araddr; wire [3:0] bda_arid;
    wire [7:0] bda_arlen; wire [2:0] bda_arsize; wire [1:0] bda_arburst;
    wire bda_rvalid, bda_rready; wire [31:0] bda_rdata; wire [1:0] bda_rresp;
    wire [3:0] bda_rid; wire bda_rlast;

    Imemory_subsystem u_imemory (
        .clk_i(clk_i), .rst_i(rst_i), .ddr_init_done_i(ddr_init_done_i),
        .cpu_awvalid_i(l2_m_i_awvalid), .cpu_awready_o(l2_m_i_awready), .cpu_awaddr_i(l2_m_i_awaddr),
        .cpu_awid_i(l2_m_i_awid), .cpu_awlen_i(l2_m_i_awlen), .cpu_awsize_i(l2_m_i_awsize),
        .cpu_awburst_i(l2_m_i_awburst), .cpu_wvalid_i(l2_m_i_wvalid), .cpu_wready_o(l2_m_i_wready),
        .cpu_wdata_i(l2_m_i_wdata), .cpu_wstrb_i(l2_m_i_wstrb), .cpu_wlast_i(l2_m_i_wlast),
        .cpu_bvalid_o(l2_m_i_bvalid), .cpu_bready_i(l2_m_i_bready), .cpu_bresp_o(l2_m_i_bresp),
        .cpu_bid_o(l2_m_i_bid), .cpu_arvalid_i(l2_m_i_arvalid), .cpu_arready_o(l2_m_i_arready),
        .cpu_araddr_i(l2_m_i_araddr), .cpu_arid_i(l2_m_i_arid), .cpu_arlen_i(l2_m_i_arlen),
        .cpu_arsize_i(l2_m_i_arsize), .cpu_arburst_i(l2_m_i_arburst), .cpu_rvalid_o(l2_m_i_rvalid),
        .cpu_rready_i(l2_m_i_rready), .cpu_rdata_o(l2_m_i_rdata), .cpu_rresp_o(l2_m_i_rresp),
        .cpu_rid_o(l2_m_i_rid), .cpu_rlast_o(l2_m_i_rlast), .boot_arvalid_o(ib_arvalid),
        .boot_arready_i(ib_arready), .boot_araddr_o(ib_araddr), .boot_arid_o(ib_arid),
        .boot_arlen_o(ib_arlen), .boot_arsize_o(ib_arsize), .boot_arburst_o(ib_arburst),
        .boot_rvalid_i(ib_rvalid), .boot_rready_o(ib_rready), .boot_rdata_i(ib_rdata),
        .boot_rresp_i(ib_rresp), .boot_rid_i(ib_rid), .boot_rlast_i(ib_rlast),
        .dma_r3_addr_base_o(dma_r3_addr_base_o), .dma_r3_filesize_o(dma_r3_filesize_o),
        .dma_r3_read_start_o(dma_r3_read_start_o), .dma_r3_tvalid_i(dma_r3_tvalid_i),
        .dma_r3_tready_o(dma_r3_tready_o), .dma_r3_tdata_i(dma_r3_tdata_i),
        .dma_r3_tlast_i(dma_r3_tlast_i)
    );

    // Dmemory remains the owner of the legacy R2/W1 DMA streams.  Unified L2
    // line traffic is now carried by the AXI path above, so R2 is a direct
    // bypass for the Dmemory endpoint's non-cacheable reads.
    wire [31:0] l2_cmd_addr,l2_cmd_words,l2_data;
    wire l2_cmd_start,l2_data_valid,l2_data_ready,l2_data_last;
    assign dma_r2_addr_base_o = l2_cmd_addr;
    assign dma_r2_filesize_o  = l2_cmd_words;
    assign dma_r2_read_start_o = l2_cmd_start;
    assign l2_data_valid = dma_r2_tvalid_i;
    assign l2_data = dma_r2_tdata_i;
    assign l2_data_last = dma_r2_tlast_i;
    assign dma_r2_tready_o = l2_data_ready;

    Dmemory_subsystem u_dmemory (
        .clk_i(clk_i), .rst_i(rst_i), .ddr_init_done_i(ddr_init_done_i),
        .s_awvalid_i(mx_awvalid), .s_awready_o(mx_awready), .s_awaddr_i(mx_awaddr),
        .s_awid_i(mx_awid), .s_awlen_i(mx_awlen), .s_awsize_i(mx_awsize),
        .s_awburst_i(mx_awburst), .s_awlock_i(mx_awlock), .s_awcache_i(mx_awcache),
        .s_awprot_i(mx_awprot), .s_awqos_i(mx_awqos), .s_awregion_i(mx_awregion),
        .s_wvalid_i(mx_wvalid), .s_wready_o(mx_wready), .s_wdata_i(mx_wdata),
        .s_wstrb_i(mx_wstrb), .s_wlast_i(mx_wlast), .s_bvalid_o(mx_bvalid),
        .s_bready_i(mx_bready), .s_bresp_o(mx_bresp), .s_bid_o(mx_bid),
        .s_arvalid_i(mx_arvalid), .s_arready_o(mx_arready), .s_araddr_i(mx_araddr),
        .s_arid_i(mx_arid), .s_arlen_i(mx_arlen), .s_arsize_i(mx_arsize),
        .s_arburst_i(mx_arburst), .s_arlock_i(mx_arlock), .s_arcache_i(mx_arcache),
        .s_arprot_i(mx_arprot), .s_arqos_i(mx_arqos), .s_arregion_i(mx_arregion),
        .s_rvalid_o(mx_rvalid), .s_rready_i(mx_rready), .s_rdata_o(mx_rdata),
        .s_rresp_o(mx_rresp), .s_rid_o(mx_rid), .s_rlast_o(mx_rlast),
        .boot_awvalid_o(bda_awvalid), .boot_awready_i(bda_awready),
        .boot_awaddr_o(bda_awaddr), .boot_awid_o(bda_awid), .boot_awlen_o(bda_awlen),
        .boot_awsize_o(bda_awsize), .boot_awburst_o(bda_awburst),
        .boot_wvalid_o(bda_wvalid), .boot_wready_i(bda_wready), .boot_wdata_o(bda_wdata),
        .boot_wstrb_o(bda_wstrb), .boot_wlast_o(bda_wlast), .boot_bvalid_i(bda_bvalid),
        .boot_bready_o(bda_bready), .boot_bresp_i(bda_bresp), .boot_bid_i(bda_bid),
        .boot_arvalid_o(bda_arvalid), .boot_arready_i(bda_arready),
        .boot_araddr_o(bda_araddr), .boot_arid_o(bda_arid), .boot_arlen_o(bda_arlen),
        .boot_arsize_o(bda_arsize), .boot_arburst_o(bda_arburst),
        .boot_rvalid_i(bda_rvalid), .boot_rready_o(bda_rready), .boot_rdata_i(bda_rdata),
        .boot_rresp_i(bda_rresp), .boot_rid_i(bda_rid), .boot_rlast_i(bda_rlast),
        .dma_w1_addr_base_o(dma_w1_addr_base_o), .dma_w1_filesize_o(dma_w1_filesize_o),
        .dma_w1_write_start_o(dma_w1_write_start_o), .dma_w1_tvalid_o(dma_w1_tvalid_o),
        .dma_w1_tready_i(dma_w1_tready_i), .dma_w1_tdata_o(dma_w1_tdata_o),
        .dma_w1_tstrb_o(dma_w1_tstrb_o), .dma_w1_done_i(dma_w1_done_i),
        .dma_w1_error_i(dma_w1_error_i),
        .dma_r2_addr_base_o(l2_cmd_addr),
        .dma_r2_filesize_o(l2_cmd_words), .dma_r2_read_start_o(l2_cmd_start),
        .dma_r2_tvalid_i(l2_data_valid), .dma_r2_tready_o(l2_data_ready),
        .dma_r2_tdata_i(l2_data), .dma_r2_tlast_i(l2_data_last)
    );

    // One physical 64 KiB array: I and D ports observe the same Boot image.
    soc_boot_sram #(.INIT_FILE(BOOT_INIT_FILE)) u_boot_sram (
        .clk_i(clk_i), .rst_i(rst_i), .i_arvalid_i(ib_arvalid),
        .i_arready_o(ib_arready), .i_araddr_i(ib_araddr), .i_arid_i(ib_arid),
        .i_arlen_i(ib_arlen), .i_arsize_i(ib_arsize), .i_arburst_i(ib_arburst),
        .i_rvalid_o(ib_rvalid), .i_rready_i(ib_rready), .i_rdata_o(ib_rdata),
        .i_rresp_o(ib_rresp), .i_rid_o(ib_rid), .i_rlast_o(ib_rlast),
        .d_awvalid_i(bda_awvalid), .d_awready_o(bda_awready), .d_awaddr_i(bda_awaddr),
        .d_awid_i(bda_awid), .d_awlen_i(bda_awlen), .d_awsize_i(bda_awsize),
        .d_awburst_i(bda_awburst), .d_wvalid_i(bda_wvalid), .d_wready_o(bda_wready),
        .d_wdata_i(bda_wdata), .d_wstrb_i(bda_wstrb), .d_wlast_i(bda_wlast),
        .d_bvalid_o(bda_bvalid), .d_bready_i(bda_bready), .d_bresp_o(bda_bresp),
        .d_bid_o(bda_bid), .d_arvalid_i(bda_arvalid), .d_arready_o(bda_arready),
        .d_araddr_i(bda_araddr), .d_arid_i(bda_arid), .d_arlen_i(bda_arlen),
        .d_arsize_i(bda_arsize), .d_arburst_i(bda_arburst), .d_rvalid_o(bda_rvalid),
        .d_rready_i(bda_rready), .d_rdata_o(bda_rdata), .d_rresp_o(bda_rresp),
        .d_rid_o(bda_rid), .d_rlast_o(bda_rlast)
    );
endmodule

