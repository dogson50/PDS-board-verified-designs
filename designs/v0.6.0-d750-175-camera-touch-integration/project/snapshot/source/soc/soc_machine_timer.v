// RV32 machine timer. MMIO base 0x10007000; time uses D750's rdtime counter.
// +0/+4: read-only time low/high; +8/+c: compare low/high; +10: ID.
// Compare resets disabled (all ones). Partial compare writes return SLVERR.
// Use the RV32 sequence cmp.lo=-1, cmp.hi=new.hi, cmp.lo=new.lo.
// MTIP is a level with two registered comparison stages; software never
// clears mip. A changed compare is reflected within three clock edges.
// The compare update is explicitly disarmed until the final low-word write.
// Without this gate, the required low=-1/high/new-low sequence can expose a
// transient high-word match and generate an interrupt before the new deadline
// is installed.
`timescale 1ns/1ps
module soc_machine_timer (
    input wire clk_i, input wire rst_i, input wire [63:0] time_i,
    input wire wr_valid_i, input wire [11:0] wr_addr_i,
    input wire [31:0] wr_data_i, input wire [3:0] wr_strb_i,
    output reg [1:0] wr_resp_o,
    input wire [11:0] rd_addr_i,
    output reg [31:0] rd_data_o, output reg [1:0] rd_resp_o,
    output reg irq_o
);
    reg [31:0] compare_lo_q, compare_hi_q;
    reg compare_armed_q;
    reg low_ge_q, high_eq_q, high_gt_q;
    always @* begin
        wr_resp_o=2'b00;
        if (wr_addr_i!=12'h008 && wr_addr_i!=12'h00c) wr_resp_o=2'b11;
        else if (wr_strb_i!=4'hf) wr_resp_o=2'b10;
        rd_data_o=0;rd_resp_o=2'b00;
        case(rd_addr_i)
            12'h000: rd_data_o=time_i[31:0];
            12'h004: rd_data_o=time_i[63:32];
            12'h008: rd_data_o=compare_lo_q;
            12'h00c: rd_data_o=compare_hi_q;
            12'h010: rd_data_o=32'h58544d31; // XTM1
            default:rd_resp_o=2'b11;
        endcase
    end
    always @(posedge clk_i) begin
        if(rst_i)begin
            compare_lo_q<=32'hffffffff;compare_hi_q<=32'hffffffff;
            compare_armed_q<=1'b0;
            low_ge_q<=0;high_eq_q<=0;high_gt_q<=0;irq_o<=0;
        end else begin
            if(wr_valid_i && wr_resp_o==2'b00)begin
                // Any half of an RV32 compare update disarms the level. The
                // final low-word write is the commit point for the pair.
                if(wr_addr_i==12'h008)begin
                    compare_lo_q<=wr_data_i;
                    compare_armed_q<=wr_data_i!=32'hffffffff;
                end
                if(wr_addr_i==12'h00c)begin
                    compare_hi_q<=wr_data_i;
                    compare_armed_q<=1'b0;
                end
            end
            low_ge_q<=time_i[31:0]>=compare_lo_q;
            high_eq_q<=time_i[63:32]==compare_hi_q;
            high_gt_q<=time_i[63:32]>compare_hi_q;
            irq_o<=compare_armed_q && (high_gt_q || (high_eq_q && low_ge_q));
        end
    end
endmodule
