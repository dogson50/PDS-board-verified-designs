`timescale 1ns/1ps
module tb_npu_endpoint_model;
    reg ui_clk = 1'b0, npu_clk = 1'b0, rst_n = 1'b0;
    always #5 ui_clk = ~ui_clk;
    always #10 npu_clk = ~npu_clk;

    reg wr_valid = 0, wr_rsp_ready = 0, rd_valid = 0, rd_rsp_ready = 0;
    wire wr_ready, wr_rsp_valid, rd_ready, rd_rsp_valid, irq;
    reg [11:0] wr_addr = 0, rd_addr = 0;
    reg [31:0] wr_data = 0;
    wire [31:0] rd_data;
    wire nw_req, nw_grant, nw_take, nw_done, nw_error, nw_pending;
    wire [31:0] nw_addr;
    wire [15:0] nw_beats;
    wire [255:0] nw_data;
    wire [31:0] nw_strb;
    wire nr_req, nr_grant, nr_valid, nr_done, nr_error;
    wire [31:0] nr_addr;
    wire [15:0] nr_beats;
    wire [255:0] nr_data;
    reg inject_read_error = 1'b0, inject_write_error = 1'b0;

    npu_soc_endpoint ep (
        .clk(ui_clk), .rst_n(rst_n), .npu_clk(npu_clk), .npu_rst_n(rst_n),
        .wr_valid_i(wr_valid), .wr_ready_o(wr_ready), .wr_addr_i(wr_addr), .wr_data_i(wr_data),
        .wr_rsp_valid_o(wr_rsp_valid), .wr_rsp_ready_i(wr_rsp_ready),
        .rd_valid_i(rd_valid), .rd_ready_o(rd_ready), .rd_addr_i(rd_addr), .rd_data_o(rd_data),
        .rd_rsp_valid_o(rd_rsp_valid), .rd_rsp_ready_i(rd_rsp_ready), .irq_o(irq),
        .nw_req_o(nw_req), .nw_grant_i(nw_grant), .nw_addr_o(nw_addr), .nw_beats_o(nw_beats),
        .nw_data_o(nw_data), .nw_strb_o(nw_strb), .nw_take_i(nw_take), .nw_done_i(nw_done),
        .nw_error_i(nw_error), .nw_pending_b_i(nw_pending),
        .nr_req_o(nr_req), .nr_grant_i(nr_grant), .nr_addr_o(nr_addr), .nr_beats_o(nr_beats),
        .nr_data_i(nr_data), .nr_valid_i(nr_valid), .nr_done_i(nr_done), .nr_error_i(nr_error)
    );

    npu_dma_model #(.MEM_BYTES(1<<20)) ddr (
        .clk(ui_clk), .rst_n(rst_n),
        .inject_read_error(inject_read_error), .inject_write_error(inject_write_error),
        .nw_req_i(nw_req), .nw_grant_o(nw_grant), .nw_addr_i(nw_addr), .nw_beats_i(nw_beats),
        .nw_data_i(nw_data), .nw_strb_i(nw_strb), .nw_take_o(nw_take), .nw_done_o(nw_done),
        .nw_error_o(nw_error), .nw_pending_b_o(nw_pending),
        .nr_req_i(nr_req), .nr_grant_o(nr_grant), .nr_addr_i(nr_addr), .nr_beats_i(nr_beats),
        .nr_data_o(nr_data), .nr_valid_o(nr_valid), .nr_done_o(nr_done), .nr_error_o(nr_error)
    );

    task automatic mmio_write(input [11:0] a, input [31:0] d);
        begin
            @(negedge ui_clk); wr_addr <= a; wr_data <= d; wr_valid <= 1'b1;
            do @(posedge ui_clk); while (!wr_ready);
            @(negedge ui_clk); wr_valid <= 1'b0;
            do @(posedge ui_clk); while (!wr_rsp_valid);
            @(negedge ui_clk); wr_rsp_ready <= 1'b1;
            @(posedge ui_clk); @(negedge ui_clk); wr_rsp_ready <= 1'b0;
        end
    endtask
    task automatic mmio_read(input [11:0] a, output [31:0] d);
        begin
            @(negedge ui_clk); rd_addr <= a; rd_valid <= 1'b1;
            do @(posedge ui_clk); while (!rd_ready);
            @(negedge ui_clk); rd_valid <= 1'b0;
            do @(posedge ui_clk); while (!rd_rsp_valid);
            d = rd_data;
            @(negedge ui_clk); rd_rsp_ready <= 1'b1;
            @(posedge ui_clk); @(negedge ui_clk); rd_rsp_ready <= 1'b0;
        end
    endtask

    integer i, ch, tries;
    reg [31:0] status;
    initial begin
        for (i = 0; i < (1<<20); i = i + 1) ddr.mem[i] = 8'h5a;
        for (i = 0; i < 16; i = i + 1) ddr.mem['h108+i] = 8'h81 + i*7;
        repeat (8) @(negedge ui_clk);
        rst_n = 1'b1;
        repeat (12) @(negedge ui_clk);
        mmio_read(12'h000, status);
        if (status !== 32'h4e505532) $fatal(1, "NPU ID mismatch %h", status);
        for (ch = 1; ch <= 16; ch = ch + 1) begin
            mmio_write(12'h204, 'h108);
            mmio_write(12'h208, 'h2008);
            mmio_write(12'h20c, 16);
            mmio_write(12'h214, ch);
            mmio_write(12'h218, 3);
            mmio_write(12'h200, 1);
            tries = 0; status = 0;
            while (!status[1] && tries < 10000) begin
                mmio_read(12'h200, status);
                tries = tries + 1;
            end
            if (!status[1] || status[3:2] != 0) $fatal(1, "native status ch=%0d %h", ch, status);
            for (i = 0; i < ch*16; i = i + 1)
                if (ddr.mem['h2008+i] !== ((i%16==0) ? ddr.mem['h108+i/16] : 8'h00))
                    $fatal(1, "native golden ch=%0d byte=%0d got=%h", ch, i, ddr.mem['h2008+i]);
            if (ddr.mem['h2007] !== 8'h5a || ddr.mem['h2008+ch*16] !== 8'h5a)
                $fatal(1, "native guard ch=%0d", ch);
            mmio_write(12'h200, 2);
            for (i = 0; i < 512; i = i + 1) ddr.mem['h2000+i] = 8'h5a;
        end
        // Exercise the same error/status path used by the integrated DMA.
        inject_read_error = 1'b1;
        mmio_write(12'h204, 'h108); mmio_write(12'h208, 'h2008);
        mmio_write(12'h20c, 16); mmio_write(12'h214, 8); mmio_write(12'h218, 3);
        mmio_write(12'h200, 1); tries = 0; status = 0;
        while (!status[1] && tries < 10000) begin mmio_read(12'h200, status); tries = tries + 1; end
        if (!status[1] || status[3:2] != 2) $fatal(1, "read error status %h", status);
        inject_read_error = 1'b0; mmio_write(12'h200, 2);
        inject_write_error = 1'b1;
        mmio_write(12'h204, 'h108); mmio_write(12'h208, 'h2008);
        mmio_write(12'h20c, 16); mmio_write(12'h214, 8); mmio_write(12'h218, 3);
        mmio_write(12'h200, 1); tries = 0; status = 0;
        while (!status[1] && tries < 10000) begin mmio_read(12'h200, status); tries = tries + 1; end
        if (!status[1] || status[3:2] != 2) $fatal(1, "write error status %h", status);
        $display("NPU_ENDPOINT_PASS native_tensor channels=16 read_error=2 write_error=2 irq=%b", irq);
        $finish;
    end
    initial begin
        #20000000;
        $fatal(1, "NPU endpoint timeout");
    end
endmodule
