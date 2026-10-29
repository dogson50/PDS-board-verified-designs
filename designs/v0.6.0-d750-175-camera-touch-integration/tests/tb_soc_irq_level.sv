`timescale 1ns/1ps

module tb_soc_irq_level;
    logic clk = 1'b0;
    logic rst = 1'b1;
    logic [31:0] irq_i = 32'd0;
    logic [31:0] clear_i = 32'd0;
    logic eoi_i = 1'b0;
    wire irq_o;
    wire [31:0] pending_o;
    wire [31:0] active_o;
    wire [4:0] active_id_o;
    wire [4:0] active_priority_o;

    always #5 clk = ~clk;

    soc_irq_controller #(.IRQ_COUNT(32), .PRIORITY_WIDTH(5),
                         .NESTING_DEPTH(4), .USE_PRIORITY_INPUT(0)) dut (
        .clk_i(clk), .rst_i(rst), .irq_i(irq_i), .irq_o(irq_o),
        .irq_clear_i(clear_i), .pending_o(pending_o), .priority_i(160'd0),
        .irq_eoi_i(eoi_i), .active_o(active_o), .active_id_o(active_id_o),
        .active_priority_o(active_priority_o));

    task automatic tick;
        begin @(posedge clk); #1; end
    endtask

    initial begin
        tick(); rst = 1'b0;
        // IRQ1 models the C10 ready indication and stays high after claim.
        irq_i[1] = 1'b1;
        tick();
        if (!irq_o || !pending_o[1]) $fatal(1, "level source did not pend");
        clear_i[1] = 1'b1;
        tick();
        clear_i[1] = 1'b0;
        if (pending_o[1] || irq_o) $fatal(1, "claimed high level re-pended");
        repeat (3) begin
            tick();
            if (pending_o[1] || irq_o) $fatal(1, "held high source caused IRQ storm");
        end
        // A low interval re-arms the source, and a subsequent edge is visible.
        irq_i[1] = 1'b0;
        tick();
        irq_i[1] = 1'b1;
        tick();
        if (!pending_o[1] || !irq_o) $fatal(1, "re-armed level source did not pend");
        $display("SOC_IRQ_LEVEL_REARM_PASS");
        $finish;
    end
endmodule
