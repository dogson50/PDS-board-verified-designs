`timescale 1ns/1ps
// Local AXI register test; SD/UART children are not exercised here.
module tb_touch_irq_mmio;
    reg clk=0,rst=1;
    always #5 clk=~clk;
    reg aw=0,w=0,ar=0,br=0,rr=0;
    reg [31:0] wa=0,wd=0,ra=0;
    reg [3:0] strobe=15;
    wire awready,wready,bvalid,arready,rvalid;
    wire [31:0] rd;
    wire [1:0] bre,rre,mode;
    wire en;
    wire [31:0] clear;
    wire eoi;
    integer clears=0,eois=0;
    always @(posedge clk) begin
        if (clear != 0) clears=clears+1;
        if (eoi) eois=eois+1;
    end
    soc_peripheral_subsystem dut (
        .clk_i(clk),.rst_i(rst),.timer_time_i(64'd0),
        .s_awvalid_i(aw),.s_awready_o(awready),.s_awaddr_i(wa),.s_awid_i(4'd0),
        .s_awlen_i(8'd0),.s_awsize_i(3'd2),.s_awburst_i(2'd1),
        .s_awlock_i(1'b0),.s_awcache_i(4'd0),.s_awprot_i(3'd0),
        .s_awqos_i(4'd0),.s_awregion_i(4'd0),
        .s_wvalid_i(w),.s_wready_o(wready),.s_wdata_i(wd),.s_wstrb_i(strobe),.s_wlast_i(1'b1),
        .s_bvalid_o(bvalid),.s_bready_i(br),.s_bresp_o(bre),
        .s_arvalid_i(ar),.s_arready_o(arready),.s_araddr_i(ra),.s_arid_i(4'd0),
        .s_arlen_i(8'd0),.s_arsize_i(3'd2),.s_arburst_i(2'd1),
        .s_arlock_i(1'b0),.s_arcache_i(4'd0),.s_arprot_i(3'd0),
        .s_arqos_i(4'd0),.s_arregion_i(4'd0),
        .s_rvalid_o(rvalid),.s_rready_i(rr),.s_rdata_o(rd),.s_rresp_o(rre),
        .irq_pending_i(32'd4),.irq_clear_o(clear),.irq_eoi_o(eoi),
        .touch_irq_enable_o(en),.touch_irq_mode_o(mode),
        .touch_irq_sample_i(1'b1),.touch_irq_ready_i(1'b1)
    );
    task tick; begin @(posedge clk); #1; end endtask
    task write_reg;
        input [31:0] address,data;
        input [3:0] bytes;
        begin
            @(negedge clk); aw=1; wa=address;
            tick; while(!awready && !dut.wr_aw_hold_r) tick;
            @(negedge clk); aw=0;
            tick; tick; // Deliberately separate AW and W.
            @(negedge clk); w=1; wd=data; strobe=bytes;
            tick;
            @(negedge clk); w=0;
            while(!bvalid) tick;
            if(bre != 0) $fatal(1,"write response error at %h",address);
            tick; tick; // Stall B response; command must fire only once.
            @(negedge clk); br=1; tick;
            @(negedge clk); br=0; tick;
        end
    endtask
    task read_reg;
        input [31:0] address,expected;
        begin
            @(negedge clk); ar=1; ra=address; tick;
            @(negedge clk); ar=0;
            while(!rvalid) tick;
            if(rd !== expected || rre != 0) $fatal(1,"read %h got %h expected %h",address,rd,expected);
            @(negedge clk); rr=1; tick;
            @(negedge clk); rr=0; tick;
        end
    endtask
    initial begin
        tick; tick; @(negedge clk); rst=0; tick;
        read_reg(32'h1000400c,32'h44324d31);
        read_reg(32'h10007010,32'h58544d31);
        read_reg(32'h10006034,0);
        read_reg(32'h10006038,3);
        write_reg(32'h10006034,3,1);
        if(en !== 1 || mode !== 1) $fatal(1,"IRQ enable/mode output mismatch");
        read_reg(32'h10006034,3);
        write_reg(32'h10006034,0,2); // Ignore byte1; control sits in byte0.
        read_reg(32'h10006034,3);
        write_reg(32'h10006034,7,15);
        read_reg(32'h10006034,7);
        read_reg(32'h10005000,4);
        write_reg(32'h10005000,4,15);
        write_reg(32'h10005004,1,15);
        if(clears != 1 || eois != 1) $fatal(1,"clear/EOI strobe repeated under backpressure");
        write_reg(32'h10006034,0,15);
        if(en !== 0) $fatal(1,"disable failed");
        $display("PASS touch IRQ MMIO enable/mode/status/byte-strobes/AW-W-order/backpressure/clear/EOI");
        $finish;
    end
    initial begin #100000; $fatal(1,"timeout"); end
endmodule
