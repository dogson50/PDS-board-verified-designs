`timescale 1ns/1ps

module tb_axi32_loader_write_adapter;
    reg clk = 1'b0;
    always #4 clk = ~clk;
    reg rst = 1'b1;
    reg loader_valid = 1'b0;
    wire loader_ready;
    reg [3:0] loader_we = 4'b0100;
    reg [13:0] loader_addr = 14'h0123;
    reg [31:0] loader_wdata = 32'hAABBCCDD;
    wire busy;
    wire awvalid; reg awready = 1'b0; wire [31:0] awaddr; wire [3:0] awid;
    wire [7:0] awlen; wire [2:0] awsize; wire [1:0] awburst;
    wire awlock; wire [3:0] awcache; wire [2:0] awprot; wire [3:0] awqos, awregion;
    wire wvalid; reg wready = 1'b1; wire [31:0] wdata; wire [3:0] wstrb; wire wlast;
    reg bvalid = 1'b0; wire bready; reg [1:0] bresp = 2'b00; reg [3:0] bid = 4'hf; wire error;
    integer errors = 0;
    integer aw_count = 0, w_count = 0, b_count = 0;

    axi32_loader_write_adapter #(.ADDR_WIDTH(14)) dut (
        .clk_i(clk), .rst_i(rst), .loader_valid_i(loader_valid),
        .loader_ready_o(loader_ready), .loader_we_i(loader_we),
        .loader_addr_i(loader_addr), .loader_wdata_i(loader_wdata), .busy_o(busy),
        .awvalid_o(awvalid), .awready_i(awready), .awaddr_o(awaddr), .awid_o(awid),
        .awlen_o(awlen), .awsize_o(awsize), .awburst_o(awburst), .awlock_o(awlock),
        .awcache_o(awcache), .awprot_o(awprot), .awqos_o(awqos), .awregion_o(awregion),
        .wvalid_o(wvalid), .wready_i(wready), .wdata_o(wdata), .wstrb_o(wstrb),
        .wlast_o(wlast), .bvalid_i(bvalid), .bready_o(bready), .bresp_i(bresp), .bid_i(bid), .error_o(error)
    );

    always @(posedge clk) begin
        if (awvalid && awready) begin
            aw_count <= aw_count + 1;
            if (awaddr !== (loader_addr << 2) || awid !== 4'hf || awlen !== 0 ||
                awsize !== 3'd2 || awburst !== 2'b01)
                errors <= errors + 1;
        end
        if (wvalid && wready) begin
            w_count <= w_count + 1;
            if (wdata !== loader_wdata || wstrb !== loader_we || !wlast)
                errors <= errors + 1;
        end
        if (bvalid && bready) b_count <= b_count + 1;
    end

    initial begin
        repeat (3) @(posedge clk); rst = 1'b0;
        loader_valid = 1'b1;
        wait (loader_ready); @(posedge clk); loader_valid = 1'b0;
        repeat (2) @(posedge clk);
        if (aw_count != 0 || w_count != 1 || !busy) errors = errors + 1;
        awready = 1'b1;
        wait (aw_count == 1); repeat (2) @(posedge clk);
        bvalid = 1'b1;
        wait (b_count == 1); @(posedge clk); bvalid = 1'b0;
        wait (loader_ready);
        if (w_count != 1 || aw_count != 1 || b_count != 1 || busy || errors != 0) begin
            $display("# UART_DOWNLOAD_FAIL: AXI loader adapter handshake errors=%0d aw=%0d w=%0d b=%0d", errors, aw_count, w_count, b_count);
            $finish;
        end
        $display("# UART_DOWNLOAD_ADAPTER_PASS: decoupled AW/W and B response handshake passed");
        $finish;
    end
endmodule
