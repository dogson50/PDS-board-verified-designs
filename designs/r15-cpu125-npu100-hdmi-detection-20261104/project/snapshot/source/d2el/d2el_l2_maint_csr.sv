// SPDX-License-Identifier: MIT
// AXI-Lite endpoint, mapped at 0x10004000 by the peripheral decoder.
// Commands are posted: B acknowledges acceptance, STATUS reports completion.
// Never wait for L2 completion before B: that would deadlock an MMIO access
// passing through the L2 bypass path. Software must drain L1 with Zicbom and
// FENCE before submission and poll completion before handing memory to DMA.
module d2el_l2_maint_csr (
    input wire clk, reset,
    input wire s_awvalid, output wire s_awready, input wire [11:0] s_awaddr,
    input wire s_wvalid, output wire s_wready,
    input wire [31:0] s_wdata, input wire [3:0] s_wstrb,
    output reg s_bvalid, input wire s_bready, output reg [1:0] s_bresp,
    input wire s_arvalid, output wire s_arready, input wire [11:0] s_araddr,
    output reg s_rvalid, input wire s_rready,
    output reg [31:0] s_rdata, output reg [1:0] s_rresp,
    output wire maint_valid, input wire maint_ready,
    output wire [1:0] maint_cmd, output wire [31:0] maint_addr,
    input wire maint_done, maint_error
);
    localparam IDLE=3'd0, POSTED=3'd1, SEND=3'd2, WAIT_DONE=3'd3;
    reg [2:0] state;
    reg aw_full, w_full;
    reg [11:0] aw_addr;
    reg [31:0] w_data, address, active_address, completed;
    reg [3:0] w_strb;
    reg [1:0] command;
    reg half_line, done_sticky, error_sticky, rejected_sticky;
    wire busy = state != IDLE;
    assign s_awready = !reset && !aw_full && !s_bvalid;
    assign s_wready = !reset && !w_full && !s_bvalid;
    assign s_arready = !reset && !s_rvalid;
    assign maint_valid = state == SEND;
    assign maint_cmd = command;
    assign maint_addr = {active_address[31:6],half_line,5'b0};
    integer b;
    always @(posedge clk) begin
        if (reset) begin
            state<=IDLE; aw_full<=0; w_full<=0; aw_addr<=0; w_data<=0; w_strb<=0;
            address<=0; active_address<=0; command<=0; half_line<=0;
            done_sticky<=0; error_sticky<=0; rejected_sticky<=0; completed<=0;
            s_bvalid<=0; s_bresp<=0; s_rvalid<=0; s_rdata<=0; s_rresp<=0;
        end else begin
            if(s_awvalid && s_awready) begin aw_full<=1; aw_addr<=s_awaddr; end
            if(s_wvalid && s_wready) begin w_full<=1; w_data<=s_wdata; w_strb<=s_wstrb; end
            if(s_bvalid && s_bready) begin
                s_bvalid<=0;
                if(state==POSTED) state<=SEND;
            end
            if(aw_full && w_full && !s_bvalid) begin
                aw_full<=0; w_full<=0; s_bvalid<=1; s_bresp<=0;
                case(aw_addr)
                    12'h000: begin
                        for(b=0;b<4;b=b+1) if(w_strb[b]) address[b*8+:8]<=w_data[b*8+:8];
                    end
                    12'h004: begin
                        if(!busy && w_strb==4'hf && (w_data==2 || w_data==3) &&
                           address>=32'h84000000 && address<=32'h8fffffff) begin
                            active_address<=address; command<=w_data[1:0]; half_line<=0;
                            done_sticky<=0; error_sticky<=0; rejected_sticky<=0; state<=POSTED;
                        end else begin s_bresp<=2'b10; rejected_sticky<=1; end
                    end
                    default: s_bresp<=2'b10;
                endcase
            end
            if(s_rvalid && s_rready) s_rvalid<=0;
            if(s_arvalid && s_arready) begin
                s_rvalid<=1; s_rresp<=0;
                case(s_araddr)
                    12'h000: s_rdata<=address;
                    12'h004: s_rdata<={30'b0,command};
                    12'h008: s_rdata<={28'b0,rejected_sticky,error_sticky,done_sticky,busy};
                    12'h00c: s_rdata<=32'h44324d31; // D2M1
                    12'h010: s_rdata<=completed;
                    default: begin s_rdata<=0; s_rresp<=2'b10; end
                endcase
            end
            if(state==SEND && maint_ready) state<=WAIT_DONE;
            if(state==WAIT_DONE && maint_done) begin
                error_sticky<=error_sticky | maint_error;
                if(!half_line) begin half_line<=1; state<=SEND; end
                else begin state<=IDLE; done_sticky<=1; completed<=completed+1'b1; end
            end
        end
    end
endmodule
