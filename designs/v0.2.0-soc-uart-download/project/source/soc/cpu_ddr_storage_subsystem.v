// SPDX-License-Identifier: BSD-3-Clause
// CPU storage boundary for the board-level SoC.
//
// The physical DDR AXI master belongs exclusively to DMA4DDR_ctrl_v1.  This
// wrapper exposes the CPU side as three DMA streams: I-cache fills use R3,
// D-cache/load fills use R2, and D-cache writebacks use W1.  Boot addresses
// are handled locally by one shared dual-port Boot SRAM.
`include "soc_address_map.vh"

module cpu_ddr_storage_subsystem #(
    parameter [31:0] RESET_VECTOR_ADDR = 32'h00002000,
    parameter BOOT_INIT_FILE = "",
    parameter integer UART_CLOCK_HZ = 125_000_000,
    parameter integer UART_BAUD_RATE = 921_600
) (
    input wire clk_i, input wire rst_i, input wire ddr_init_done_i,
    input wire cpu_intr_i, input wire cpu_timer_intr_i,
    input wire uart_rxd_i, output wire uart_txd_o,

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
    output wire [31:0] dma_w1_tdata_o, input wire dma_w1_done_i
);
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
    wire cpu_rst_i = rst_i || !loader_cpu_run;

    // UART download writes are injected as one-beat D-AXI transactions.  The
    // CPU is held in reset while a loader session owns this path, so the
    // simple priority mux cannot interleave CPU and loader write responses.
    wire loader_axi_busy;
    wire l_awvalid, l_awready; wire [31:0] l_awaddr; wire [3:0] l_awid;
    wire [7:0] l_awlen; wire [2:0] l_awsize; wire [1:0] l_awburst;
    wire l_awlock; wire [3:0] l_awcache; wire [2:0] l_awprot;
    wire [3:0] l_awqos, l_awregion; wire l_wvalid, l_wready;
    wire [31:0] l_wdata; wire [3:0] l_wstrb; wire l_wlast;
    wire l_bvalid, l_bready; wire [1:0] l_bresp; wire [3:0] l_bid;
    wire loader_route = uart_loader_active && !loader_cpu_run;

    wire fabric_awvalid, fabric_awready; wire [31:0] fabric_awaddr; wire [3:0] fabric_awid;
    wire [7:0] fabric_awlen; wire [2:0] fabric_awsize; wire [1:0] fabric_awburst;
    wire fabric_awlock; wire [3:0] fabric_awcache; wire [2:0] fabric_awprot;
    wire [3:0] fabric_awqos, fabric_awregion; wire fabric_wvalid, fabric_wready;
    wire [31:0] fabric_wdata; wire [3:0] fabric_wstrb; wire fabric_wlast;
    wire fabric_bvalid, fabric_bready; wire [1:0] fabric_bresp; wire [3:0] fabric_bid;
    // `soc_uart_axi` is AXI-Lite-like and has no ID/LAST ports.  The outer
    // router still carries the CPU IDs; these ties preserve them for the
    // response and declare every UART access a one-beat transaction.
    assign p_bid = p_awid;
    assign p_rid = p_arid;
    assign p_rlast = 1'b1;

    cpu_subsystem #(
        .MEM_CACHE_ADDR_MIN(`SOC_CPU_PRIVATE_CACHE_BASE),
        .MEM_CACHE_ADDR_MAX(`SOC_CPU_PRIVATE_CACHE_LIMIT)
    ) u_cpu (
        .clk_i(clk_i), .rst_i(cpu_rst_i), .reset_vector_i(RESET_VECTOR_ADDR),
        .intr_i(cpu_intr_i | uart_rx_irq), .timer_intr_i(cpu_timer_intr_i),
        .axi_i_awvalid_o(i_awvalid), .axi_i_awready_i(i_awready),
        .axi_i_awaddr_o(i_awaddr), .axi_i_awid_o(i_awid), .axi_i_awlen_o(i_awlen),
        .axi_i_awsize_o(i_awsize), .axi_i_awburst_o(i_awburst),
        .axi_i_awlock_o(i_awlock), .axi_i_awcache_o(i_awcache),
        .axi_i_awprot_o(i_awprot), .axi_i_awqos_o(i_awqos),
        .axi_i_awregion_o(i_awregion), .axi_i_wvalid_o(i_wvalid),
        .axi_i_wready_i(i_wready), .axi_i_wdata_o(i_wdata),
        .axi_i_wstrb_o(i_wstrb), .axi_i_wlast_o(i_wlast),
        .axi_i_bvalid_i(i_bvalid), .axi_i_bready_o(i_bready),
        .axi_i_bresp_i(i_bresp), .axi_i_bid_i(i_bid),
        .axi_i_arvalid_o(i_arvalid), .axi_i_arready_i(i_arready),
        .axi_i_araddr_o(i_araddr), .axi_i_arid_o(i_arid), .axi_i_arlen_o(i_arlen),
        .axi_i_arsize_o(i_arsize), .axi_i_arburst_o(i_arburst),
        .axi_i_arlock_o(i_arlock), .axi_i_arcache_o(i_arcache),
        .axi_i_arprot_o(i_arprot), .axi_i_arqos_o(i_arqos),
        .axi_i_arregion_o(i_arregion), .axi_i_rvalid_i(i_rvalid),
        .axi_i_rready_o(i_rready), .axi_i_rdata_i(i_rdata),
        .axi_i_rresp_i(i_rresp), .axi_i_rid_i(i_rid), .axi_i_rlast_i(i_rlast),
        .axi_d_awvalid_o(d_awvalid), .axi_d_awready_i(d_awready),
        .axi_d_awaddr_o(d_awaddr), .axi_d_awid_o(d_awid), .axi_d_awlen_o(d_awlen),
        .axi_d_awsize_o(d_awsize), .axi_d_awburst_o(d_awburst),
        .axi_d_awlock_o(d_awlock), .axi_d_awcache_o(d_awcache),
        .axi_d_awprot_o(d_awprot), .axi_d_awqos_o(d_awqos),
        .axi_d_awregion_o(d_awregion), .axi_d_wvalid_o(d_wvalid),
        .axi_d_wready_i(d_wready), .axi_d_wdata_o(d_wdata),
        .axi_d_wstrb_o(d_wstrb), .axi_d_wlast_o(d_wlast),
        .axi_d_bvalid_i(d_bvalid), .axi_d_bready_o(d_bready),
        .axi_d_bresp_i(d_bresp), .axi_d_bid_i(d_bid),
        .axi_d_arvalid_o(d_arvalid), .axi_d_arready_i(d_arready),
        .axi_d_araddr_o(d_araddr), .axi_d_arid_o(d_arid), .axi_d_arlen_o(d_arlen),
        .axi_d_arsize_o(d_arsize), .axi_d_arburst_o(d_arburst),
        .axi_d_arlock_o(d_arlock), .axi_d_arcache_o(d_arcache),
        .axi_d_arprot_o(d_arprot), .axi_d_arqos_o(d_arqos),
        .axi_d_arregion_o(d_arregion), .axi_d_rvalid_i(d_rvalid),
        .axi_d_rready_o(d_rready), .axi_d_rdata_i(d_rdata),
        .axi_d_rresp_i(d_rresp), .axi_d_rid_i(d_rid), .axi_d_rlast_i(d_rlast)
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
        .entry_ack_i(loader_entry_request), .cpu_bus_idle_i(cpu_bus_idle && uart_phy_idle),
        .rx_valid_i(uart_rx_valid), .rx_data_i(uart_rx_data),
        .rx_error_i(uart_rx_error), .tx_valid_o(loader_tx_valid),
        .tx_data_o(loader_tx_data), .tx_ready_i(loader_tx_ready),
        .loader_ready_i(loader_mem_ready), .loader_error_i(loader_mem_error),
        .loader_en_o(loader_mem_en), .loader_we_o(loader_mem_we),
        .loader_addr_o(loader_mem_addr), .loader_wdata_o(loader_mem_wdata),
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
    assign fabric_awvalid = loader_route ? l_awvalid : d_awvalid;
    assign fabric_awaddr  = loader_route ? l_awaddr  : d_awaddr;
    assign fabric_awid    = loader_route ? l_awid    : d_awid;
    assign fabric_awlen   = loader_route ? l_awlen   : d_awlen;
    assign fabric_awsize  = loader_route ? l_awsize  : d_awsize;
    assign fabric_awburst = loader_route ? l_awburst : d_awburst;
    assign fabric_awlock  = loader_route ? l_awlock  : d_awlock;
    assign fabric_awcache = loader_route ? l_awcache : d_awcache;
    assign fabric_awprot  = loader_route ? l_awprot  : d_awprot;
    assign fabric_awqos   = loader_route ? l_awqos   : d_awqos;
    assign fabric_awregion= loader_route ? l_awregion: d_awregion;
    assign fabric_wvalid  = loader_route ? l_wvalid  : d_wvalid;
    assign fabric_wdata   = loader_route ? l_wdata   : d_wdata;
    assign fabric_wstrb   = loader_route ? l_wstrb   : d_wstrb;
    assign fabric_wlast   = loader_route ? l_wlast   : d_wlast;
    assign l_awready = loader_route && fabric_awready;
    assign l_wready  = loader_route && fabric_wready;
    assign d_awready = !loader_route && fabric_awready;
    assign d_wready  = !loader_route && fabric_wready;
    assign d_bvalid  = !loader_route && fabric_bvalid;
    assign d_bresp   = fabric_bresp;
    assign d_bid     = fabric_bid;
    assign l_bvalid  = loader_route && fabric_bvalid;
    // Forward the selected fabric response to the loader adapter as well.
    // Leaving these wires undriven makes the adapter see X/zero BID/BRESP,
    // which can turn a perfectly completed AXI write into a spurious NAK.
    assign l_bresp   = fabric_bresp;
    assign l_bid     = fabric_bid;
    assign fabric_bready = loader_route ? l_bready : d_bready;

    assign uart_loader_owns_tx = uart_loader_active && !loader_cpu_run;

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

    soc_uart_axi u_uart_axi (
        .clk(clk_i), .resetn(!rst_i),
        .s_awaddr(p_awaddr), .s_awvalid(p_awvalid), .s_awready(p_awready),
        .s_wdata(p_wdata), .s_wstrb(p_wstrb), .s_wvalid(p_wvalid), .s_wready(p_wready),
        .s_bresp(p_bresp), .s_bvalid(p_bvalid), .s_bready(p_bready),
        .s_araddr(p_araddr), .s_arvalid(p_arvalid), .s_arready(p_arready),
        .s_rdata(p_rdata), .s_rresp(p_rresp), .s_rvalid(p_rvalid), .s_rready(p_rready),
        .tx_valid_o(app_tx_valid), .tx_data_o(app_tx_data), .tx_ready_i(app_tx_ready),
        .tx_block_i(uart_loader_owns_tx), .rx_flush_i(uart_loader_owns_tx || uart_remote_suppress),
        .rx_valid_i(app_rx_valid), .rx_data_i(app_rx_data), .rx_irq_o(uart_rx_irq)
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
        .cpu_d_arvalid_i(d_arvalid), .cpu_d_arready_o(d_arready),
        .cpu_d_araddr_i(d_araddr), .cpu_d_arid_i(d_arid), .cpu_d_arlen_i(d_arlen),
        .cpu_d_arsize_i(d_arsize), .cpu_d_arburst_i(d_arburst),
        .cpu_d_arlock_i(d_arlock), .cpu_d_arcache_i(d_arcache),
        .cpu_d_arprot_i(d_arprot), .cpu_d_arqos_i(d_arqos),
        .cpu_d_arregion_i(d_arregion), .cpu_d_rvalid_o(d_rvalid),
        .cpu_d_rready_i(d_rready), .cpu_d_rdata_o(d_rdata),
        .cpu_d_rresp_o(d_rresp), .cpu_d_rid_o(d_rid), .cpu_d_rlast_o(d_rlast),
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
        .cpu_awvalid_i(i_awvalid), .cpu_awready_o(i_awready), .cpu_awaddr_i(i_awaddr),
        .cpu_awid_i(i_awid), .cpu_awlen_i(i_awlen), .cpu_awsize_i(i_awsize),
        .cpu_awburst_i(i_awburst), .cpu_wvalid_i(i_wvalid), .cpu_wready_o(i_wready),
        .cpu_wdata_i(i_wdata), .cpu_wstrb_i(i_wstrb), .cpu_wlast_i(i_wlast),
        .cpu_bvalid_o(i_bvalid), .cpu_bready_i(i_bready), .cpu_bresp_o(i_bresp),
        .cpu_bid_o(i_bid), .cpu_arvalid_i(i_arvalid), .cpu_arready_o(i_arready),
        .cpu_araddr_i(i_araddr), .cpu_arid_i(i_arid), .cpu_arlen_i(i_arlen),
        .cpu_arsize_i(i_arsize), .cpu_arburst_i(i_arburst), .cpu_rvalid_o(i_rvalid),
        .cpu_rready_i(i_rready), .cpu_rdata_o(i_rdata), .cpu_rresp_o(i_rresp),
        .cpu_rid_o(i_rid), .cpu_rlast_o(i_rlast), .boot_arvalid_o(ib_arvalid),
        .boot_arready_i(ib_arready), .boot_araddr_o(ib_araddr), .boot_arid_o(ib_arid),
        .boot_arlen_o(ib_arlen), .boot_arsize_o(ib_arsize), .boot_arburst_o(ib_arburst),
        .boot_rvalid_i(ib_rvalid), .boot_rready_o(ib_rready), .boot_rdata_i(ib_rdata),
        .boot_rresp_i(ib_rresp), .boot_rid_i(ib_rid), .boot_rlast_i(ib_rlast),
        .dma_r3_addr_base_o(dma_r3_addr_base_o), .dma_r3_filesize_o(dma_r3_filesize_o),
        .dma_r3_read_start_o(dma_r3_read_start_o), .dma_r3_tvalid_i(dma_r3_tvalid_i),
        .dma_r3_tready_o(dma_r3_tready_o), .dma_r3_tdata_i(dma_r3_tdata_i),
        .dma_r3_tlast_i(dma_r3_tlast_i)
    );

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
        .dma_w1_done_i(dma_w1_done_i), .dma_r2_addr_base_o(dma_r2_addr_base_o),
        .dma_r2_filesize_o(dma_r2_filesize_o), .dma_r2_read_start_o(dma_r2_read_start_o),
        .dma_r2_tvalid_i(dma_r2_tvalid_i), .dma_r2_tready_o(dma_r2_tready_o),
        .dma_r2_tdata_i(dma_r2_tdata_i), .dma_r2_tlast_i(dma_r2_tlast_i)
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
