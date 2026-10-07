`timescale 1ns/1ps

// Focused D-side test for the split interconnect. I-side AXI is deliberately
// absent: it is connected directly to Imemory_subsystem in the SoC wrapper.
module tb_soc_interconnect;
    logic clk_i = 1'b0;
    logic rst_i = 1'b1;
    always #5 clk_i = ~clk_i;

    logic cpu_d_awvalid_i = 0, cpu_d_wvalid_i = 0, cpu_d_bready_i = 0;
    logic cpu_d_arvalid_i = 0, cpu_d_rready_i = 0;
    logic [31:0] cpu_d_awaddr_i = 0, cpu_d_wdata_i = 0, cpu_d_araddr_i = 0;
    logic [3:0] cpu_d_awid_i = 0, cpu_d_wstrb_i = 0, cpu_d_arid_i = 0;
    logic [7:0] cpu_d_awlen_i = 0, cpu_d_arlen_i = 0;
    logic [2:0] cpu_d_awsize_i = 3'd2, cpu_d_arsize_i = 3'd2;
    logic [1:0] cpu_d_awburst_i = 2'b01, cpu_d_arburst_i = 2'b01;
    logic cpu_d_awlock_i = 0, cpu_d_arlock_i = 0, cpu_d_wlast_i = 0;
    logic [3:0] cpu_d_awcache_i = 0, cpu_d_awqos_i = 0, cpu_d_awregion_i = 0;
    logic [2:0] cpu_d_awprot_i = 3'b001;
    logic [3:0] cpu_d_arcache_i = 0, cpu_d_arqos_i = 0, cpu_d_arregion_i = 0;
    logic [2:0] cpu_d_arprot_i = 3'b001;
    wire cpu_d_awready_o, cpu_d_wready_o, cpu_d_bvalid_o, cpu_d_arready_o;
    wire cpu_d_rvalid_o, cpu_d_rlast_o;
    wire [1:0] cpu_d_bresp_o, cpu_d_rresp_o;
    wire [3:0] cpu_d_bid_o, cpu_d_rid_o;
    wire [31:0] cpu_d_rdata_o;

    wire mem_axi_awvalid_o, mem_axi_wvalid_o, mem_axi_wlast_o, mem_axi_bready_o;
    wire mem_axi_arvalid_o, mem_axi_rready_o;
    wire [31:0] mem_axi_awaddr_o, mem_axi_wdata_o, mem_axi_araddr_o;
    wire [3:0] mem_axi_awid_o, mem_axi_wstrb_o, mem_axi_arid_o;
    wire [7:0] mem_axi_awlen_o, mem_axi_arlen_o;
    wire [2:0] mem_axi_awsize_o, mem_axi_arsize_o;
    wire [1:0] mem_axi_awburst_o, mem_axi_arburst_o;
    wire mem_axi_awlock_o, mem_axi_arlock_o;
    wire [3:0] mem_axi_awcache_o, mem_axi_awqos_o, mem_axi_awregion_o;
    wire [3:0] mem_axi_arcache_o, mem_axi_arqos_o, mem_axi_arregion_o;
    wire [2:0] mem_axi_awprot_o, mem_axi_arprot_o;
    logic mem_axi_awready_i = 0, mem_axi_wready_i = 0;
    logic mem_axi_bvalid_i = 0, mem_axi_arready_i = 0;
    logic mem_axi_rvalid_i = 0, mem_axi_rlast_i = 0;
    logic [1:0] mem_axi_bresp_i = 0, mem_axi_rresp_i = 0;
    logic [3:0] mem_axi_bid_i = 0, mem_axi_rid_i = 0;
    logic [31:0] mem_axi_rdata_i = 0;

    // A second independent AXI slave model represents the MMIO/UART target.
    wire periph_axi_awvalid_o, periph_axi_wvalid_o, periph_axi_wlast_o,
         periph_axi_bready_o, periph_axi_arvalid_o, periph_axi_rready_o;
    wire [31:0] periph_axi_awaddr_o, periph_axi_wdata_o, periph_axi_araddr_o;
    wire [3:0] periph_axi_awid_o, periph_axi_wstrb_o, periph_axi_arid_o;
    wire [7:0] periph_axi_awlen_o, periph_axi_arlen_o;
    wire [2:0] periph_axi_awsize_o, periph_axi_arsize_o;
    wire [1:0] periph_axi_awburst_o, periph_axi_arburst_o;
    wire periph_axi_awlock_o, periph_axi_arlock_o;
    wire [3:0] periph_axi_awcache_o, periph_axi_awqos_o, periph_axi_awregion_o;
    wire [3:0] periph_axi_arcache_o, periph_axi_arqos_o, periph_axi_arregion_o;
    wire [2:0] periph_axi_awprot_o, periph_axi_arprot_o;
    logic periph_axi_awready_i = 0, periph_axi_wready_i = 0;
    logic periph_axi_bvalid_i = 0, periph_axi_arready_i = 0;
    logic periph_axi_rvalid_i = 0, periph_axi_rlast_i = 0;
    logic [1:0] periph_axi_bresp_i = 0, periph_axi_rresp_i = 0;
    logic [3:0] periph_axi_bid_i = 0, periph_axi_rid_i = 0;
    logic [31:0] periph_axi_rdata_i = 0;

    soc_interconnect dut (
        .clk_i(clk_i), .rst_i(rst_i),
        .cpu_d_awvalid_i(cpu_d_awvalid_i), .cpu_d_awready_o(cpu_d_awready_o),
        .cpu_d_awaddr_i(cpu_d_awaddr_i), .cpu_d_awid_i(cpu_d_awid_i),
        .cpu_d_awlen_i(cpu_d_awlen_i), .cpu_d_awsize_i(cpu_d_awsize_i),
        .cpu_d_awburst_i(cpu_d_awburst_i), .cpu_d_awlock_i(cpu_d_awlock_i),
        .cpu_d_awcache_i(cpu_d_awcache_i), .cpu_d_awprot_i(cpu_d_awprot_i),
        .cpu_d_awqos_i(cpu_d_awqos_i), .cpu_d_awregion_i(cpu_d_awregion_i),
        .cpu_d_wvalid_i(cpu_d_wvalid_i), .cpu_d_wready_o(cpu_d_wready_o),
        .cpu_d_wdata_i(cpu_d_wdata_i), .cpu_d_wstrb_i(cpu_d_wstrb_i),
        .cpu_d_wlast_i(cpu_d_wlast_i), .cpu_d_bvalid_o(cpu_d_bvalid_o),
        .cpu_d_bready_i(cpu_d_bready_i), .cpu_d_bresp_o(cpu_d_bresp_o),
        .cpu_d_bid_o(cpu_d_bid_o), .cpu_d_arvalid_i(cpu_d_arvalid_i),
        .cpu_d_arready_o(cpu_d_arready_o), .cpu_d_araddr_i(cpu_d_araddr_i),
        .cpu_d_arid_i(cpu_d_arid_i), .cpu_d_arlen_i(cpu_d_arlen_i),
        .cpu_d_arsize_i(cpu_d_arsize_i), .cpu_d_arburst_i(cpu_d_arburst_i),
        .cpu_d_arlock_i(cpu_d_arlock_i), .cpu_d_arcache_i(cpu_d_arcache_i),
        .cpu_d_arprot_i(cpu_d_arprot_i), .cpu_d_arqos_i(cpu_d_arqos_i),
        .cpu_d_arregion_i(cpu_d_arregion_i), .cpu_d_rvalid_o(cpu_d_rvalid_o),
        .cpu_d_rready_i(cpu_d_rready_i), .cpu_d_rdata_o(cpu_d_rdata_o),
        .cpu_d_rresp_o(cpu_d_rresp_o), .cpu_d_rid_o(cpu_d_rid_o),
        .cpu_d_rlast_o(cpu_d_rlast_o), .mem_axi_awvalid_o(mem_axi_awvalid_o),
        .mem_axi_awready_i(mem_axi_awready_i), .mem_axi_awaddr_o(mem_axi_awaddr_o),
        .mem_axi_awid_o(mem_axi_awid_o), .mem_axi_awlen_o(mem_axi_awlen_o),
        .mem_axi_awsize_o(mem_axi_awsize_o), .mem_axi_awburst_o(mem_axi_awburst_o),
        .mem_axi_awlock_o(mem_axi_awlock_o), .mem_axi_awcache_o(mem_axi_awcache_o),
        .mem_axi_awprot_o(mem_axi_awprot_o), .mem_axi_awqos_o(mem_axi_awqos_o),
        .mem_axi_awregion_o(mem_axi_awregion_o), .mem_axi_wvalid_o(mem_axi_wvalid_o),
        .mem_axi_wready_i(mem_axi_wready_i), .mem_axi_wdata_o(mem_axi_wdata_o),
        .mem_axi_wstrb_o(mem_axi_wstrb_o), .mem_axi_wlast_o(mem_axi_wlast_o),
        .mem_axi_bvalid_i(mem_axi_bvalid_i), .mem_axi_bready_o(mem_axi_bready_o),
        .mem_axi_bresp_i(mem_axi_bresp_i), .mem_axi_bid_i(mem_axi_bid_i),
        .mem_axi_arvalid_o(mem_axi_arvalid_o), .mem_axi_arready_i(mem_axi_arready_i),
        .mem_axi_araddr_o(mem_axi_araddr_o), .mem_axi_arid_o(mem_axi_arid_o),
        .mem_axi_arlen_o(mem_axi_arlen_o), .mem_axi_arsize_o(mem_axi_arsize_o),
        .mem_axi_arburst_o(mem_axi_arburst_o), .mem_axi_arlock_o(mem_axi_arlock_o),
        .mem_axi_arcache_o(mem_axi_arcache_o), .mem_axi_arprot_o(mem_axi_arprot_o),
        .mem_axi_arqos_o(mem_axi_arqos_o), .mem_axi_arregion_o(mem_axi_arregion_o),
        .mem_axi_rvalid_i(mem_axi_rvalid_i), .mem_axi_rready_o(mem_axi_rready_o),
        .mem_axi_rdata_i(mem_axi_rdata_i), .mem_axi_rresp_i(mem_axi_rresp_i),
        .mem_axi_rid_i(mem_axi_rid_i), .mem_axi_rlast_i(mem_axi_rlast_i),
        .periph_axi_awvalid_o(periph_axi_awvalid_o), .periph_axi_awready_i(periph_axi_awready_i),
        .periph_axi_awaddr_o(periph_axi_awaddr_o), .periph_axi_awid_o(periph_axi_awid_o),
        .periph_axi_awlen_o(periph_axi_awlen_o), .periph_axi_awsize_o(periph_axi_awsize_o),
        .periph_axi_awburst_o(periph_axi_awburst_o), .periph_axi_awlock_o(periph_axi_awlock_o),
        .periph_axi_awcache_o(periph_axi_awcache_o), .periph_axi_awprot_o(periph_axi_awprot_o),
        .periph_axi_awqos_o(periph_axi_awqos_o), .periph_axi_awregion_o(periph_axi_awregion_o),
        .periph_axi_wvalid_o(periph_axi_wvalid_o), .periph_axi_wready_i(periph_axi_wready_i),
        .periph_axi_wdata_o(periph_axi_wdata_o), .periph_axi_wstrb_o(periph_axi_wstrb_o),
        .periph_axi_wlast_o(periph_axi_wlast_o), .periph_axi_bvalid_i(periph_axi_bvalid_i),
        .periph_axi_bready_o(periph_axi_bready_o), .periph_axi_bresp_i(periph_axi_bresp_i),
        .periph_axi_bid_i(periph_axi_bid_i), .periph_axi_arvalid_o(periph_axi_arvalid_o),
        .periph_axi_arready_i(periph_axi_arready_i), .periph_axi_araddr_o(periph_axi_araddr_o),
        .periph_axi_arid_o(periph_axi_arid_o), .periph_axi_arlen_o(periph_axi_arlen_o),
        .periph_axi_arsize_o(periph_axi_arsize_o), .periph_axi_arburst_o(periph_axi_arburst_o),
        .periph_axi_arlock_o(periph_axi_arlock_o), .periph_axi_arcache_o(periph_axi_arcache_o),
        .periph_axi_arprot_o(periph_axi_arprot_o), .periph_axi_arqos_o(periph_axi_arqos_o),
        .periph_axi_arregion_o(periph_axi_arregion_o), .periph_axi_rvalid_i(periph_axi_rvalid_i),
        .periph_axi_rready_o(periph_axi_rready_o), .periph_axi_rdata_i(periph_axi_rdata_i),
        .periph_axi_rresp_i(periph_axi_rresp_i), .periph_axi_rid_i(periph_axi_rid_i),
        .periph_axi_rlast_i(periph_axi_rlast_i)
    );

    logic [31:0] mem [0:16383];
    logic [31:0] read_addr;
    integer read_left;
    integer errors = 0;
    integer i;
    integer ar_wait = 0;
    logic held_ar = 0;
    logic [31:0] held_araddr;

    // Small AXI slave model: first read is backpressured, then one- or
    // eight-beat responses are returned. This checks VALID stability and the
    // mux transaction lock without requiring a real memory controller.
    always @(posedge clk_i) begin
        if (rst_i) begin
            mem_axi_awready_i <= 0; mem_axi_wready_i <= 0;
            mem_axi_arready_i <= 0; mem_axi_bvalid_i <= 0;
            mem_axi_rvalid_i <= 0; mem_axi_rlast_i <= 0;
            ar_wait <= 0; held_ar <= 0;
        end else begin
            mem_axi_awready_i <= 1;
            mem_axi_wready_i <= 1;
            mem_axi_arready_i <= (ar_wait >= 2);
            if (mem_axi_arvalid_o && !mem_axi_arready_i) begin
                ar_wait <= ar_wait + 1;
                if (!held_ar) begin held_ar <= 1; held_araddr <= mem_axi_araddr_o; end
            end
            if (held_ar && mem_axi_arvalid_o && mem_axi_araddr_o != held_araddr)
                $fatal(1, "AR address changed while target was not ready");
            if (mem_axi_arvalid_o && mem_axi_arready_i) begin
                ar_wait <= 0; held_ar <= 0;
                mem_axi_rvalid_i <= 1;
                mem_axi_rid_i <= mem_axi_arid_o;
                mem_axi_rresp_i <= 0;
                mem_axi_rdata_i <= mem[mem_axi_araddr_o[15:2]];
                read_addr <= mem_axi_araddr_o + 4;
                read_left <= mem_axi_arlen_o;
                mem_axi_rlast_i <= (mem_axi_arlen_o == 0);
            end else if (mem_axi_rvalid_i && mem_axi_rready_o) begin
                if (mem_axi_rlast_i) mem_axi_rvalid_i <= 0;
                else begin
                    mem_axi_rdata_i <= mem[read_addr[15:2]];
                    read_addr <= read_addr + 4;
                    read_left <= read_left - 1;
                    mem_axi_rlast_i <= (read_left == 1);
                end
            end
            if (mem_axi_awvalid_o && mem_axi_awready_i)
                mem_axi_bid_i <= mem_axi_awid_o;
            if (mem_axi_wvalid_o && mem_axi_wready_i) begin
                mem[mem_axi_awaddr_o[15:2]] <= mem_axi_wdata_o;
                mem_axi_bvalid_i <= 1;
                mem_axi_bresp_i <= 0;
            end
            if (mem_axi_bvalid_i && mem_axi_bready_o) mem_axi_bvalid_i <= 0;
        end
    end

    // MMIO endpoint: one-beat AXI slave with an independent response path.
    always @(posedge clk_i) begin
        if (rst_i) begin
            periph_axi_awready_i <= 0; periph_axi_wready_i <= 0;
            periph_axi_bvalid_i <= 0; periph_axi_arready_i <= 0;
            periph_axi_rvalid_i <= 0; periph_axi_rlast_i <= 0;
        end else begin
            periph_axi_awready_i <= 1;
            periph_axi_wready_i <= 1;
            periph_axi_arready_i <= 1;
            if (periph_axi_awvalid_o && periph_axi_awready_i)
                periph_axi_bid_i <= periph_axi_awid_o;
            if (periph_axi_wvalid_o && periph_axi_wready_i) begin
                periph_axi_bvalid_i <= 1;
                periph_axi_bresp_i <= 0;
            end
            if (periph_axi_bvalid_i && periph_axi_bready_o)
                periph_axi_bvalid_i <= 0;
            if (periph_axi_arvalid_o && periph_axi_arready_i) begin
                periph_axi_rvalid_i <= 1;
                periph_axi_rid_i <= periph_axi_arid_o;
                periph_axi_rdata_i <= 32'hcafebabe;
                periph_axi_rresp_i <= 0;
                periph_axi_rlast_i <= 1;
            end
            if (periph_axi_rvalid_i && periph_axi_rready_o)
                periph_axi_rvalid_i <= 0;
        end
    end

    task automatic fail(input string message);
        begin $display("SOC_INTERCONNECT_FAIL: %s", message); errors = errors + 1; end
    endtask

    task automatic read_d(input [31:0] address, input [7:0] length,
                          input [31:0] expected, input [1:0] response);
        begin
            cpu_d_araddr_i <= address; cpu_d_arlen_i <= length;
            cpu_d_arid_i <= 4'h2; cpu_d_arvalid_i <= 1;
            while (!cpu_d_arready_o) @(posedge clk_i);
            @(posedge clk_i); cpu_d_arvalid_i <= 0; cpu_d_rready_i <= 1;
            while (!cpu_d_rvalid_o) @(posedge clk_i);
            if (cpu_d_rdata_o !== expected || cpu_d_rresp_o !== response ||
                !cpu_d_rlast_o || cpu_d_rid_o !== 4'h2)
                fail("D read route/response");
            @(posedge clk_i); cpu_d_rready_i <= 0;
        end
    endtask

    task automatic write_d(input [31:0] address, input [31:0] value,
                           input [1:0] response);
        begin
            cpu_d_awaddr_i <= address; cpu_d_awid_i <= 4'h6;
            cpu_d_awlen_i <= 0; cpu_d_awvalid_i <= 1;
            while (!cpu_d_awready_o) @(posedge clk_i);
            @(posedge clk_i); cpu_d_awvalid_i <= 0;
            cpu_d_wdata_i <= value; cpu_d_wstrb_i <= 4'hf;
            cpu_d_wlast_i <= 1; cpu_d_wvalid_i <= 1;
            while (!cpu_d_wready_o) @(posedge clk_i);
            @(posedge clk_i); cpu_d_wvalid_i <= 0; cpu_d_wlast_i <= 0;
            cpu_d_bready_i <= 1;
            while (!cpu_d_bvalid_o) @(posedge clk_i);
            if (cpu_d_bresp_o !== response || cpu_d_bid_o !== 4'h6)
                fail("D write route/response");
            @(posedge clk_i); cpu_d_bready_i <= 0;
        end
    endtask

    task automatic read_burst_d(input [31:0] address, input [7:0] length);
        integer beat;
        begin
            cpu_d_araddr_i <= address; cpu_d_arlen_i <= length;
            cpu_d_arid_i <= 4'h3; cpu_d_arvalid_i <= 1;
            while (!cpu_d_arready_o) @(posedge clk_i);
            @(posedge clk_i); cpu_d_arvalid_i <= 0; cpu_d_rready_i <= 1;
            for (beat = 0; beat <= length; beat = beat + 1) begin
                while (!cpu_d_rvalid_o) @(posedge clk_i);
                if (cpu_d_rid_o !== 4'h3 || cpu_d_rresp_o !== 2'b00 ||
                    cpu_d_rlast_o !== (beat == length))
                    fail("multi-beat R route or RLAST");
                @(posedge clk_i);
            end
            cpu_d_rready_i <= 0;
        end
    endtask

    initial begin
        for (i = 0; i < 16384; i = i + 1) mem[i] = 0;
        mem[0] = 32'h11112222;
        for (i = 8; i < 16; i = i + 1) mem[i] = 32'h90000000 + i;
        repeat (3) @(posedge clk_i); rst_i <= 0;
        read_d(32'h00000000, 0, 32'h11112222, 0);
        write_d(32'h00000004, 32'haabbccdd, 0);
        read_d(32'h80000000, 0, 32'h11112222, 0);
        read_burst_d(32'h00000020, 7);
        write_d(32'h10000004, 32'h55667788, 0);
        read_d(32'h10000008, 0, 32'hcafebabe, 0);
        read_d(32'h30000000, 0, 0, 2'b11);
        write_d(32'h30000004, 32'h12345678, 2'b11);
        if (errors == 0)
            $display("# SOC_INTERCONNECT_PASS: D-only decode, backpressure, Boot/DDR routing, and DECERR passed");
        else $display("SOC_INTERCONNECT_FAIL: %0d errors", errors);
        $finish;
    end

    initial begin
        repeat (5000) @(posedge clk_i);
        $display("SOC_INTERCONNECT_FAIL: simulation watchdog");
        $finish;
    end
endmodule
