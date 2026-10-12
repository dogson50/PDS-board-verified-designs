`timescale 1ns/1ps
// P11 balanced 16-bin integer DFL reducer.
// Exact contract: EXP[delta] = cy_exp.mem, numerator*256/sum, truncating division.
module post_dfl16_balanced (
    input  wire [127:0] row_i,
    output wire [31:0]  dist_o
);
    reg [31:0] exp_lut [0:255];
    initial $readmemh("rtl/post/cy_exp.mem",exp_lut);
    wire signed [7:0] v [0:15];
    wire signed [7:0] m1 [0:7];
    wire signed [7:0] m2 [0:3];
    wire signed [7:0] m3 [0:1];
    wire signed [7:0] max_w;
    wire [7:0] delta_w [0:15];
    wire [31:0] weight_w [0:15];
    wire [31:0] term_w [0:15];
    wire [31:0] sum1_w [0:7];
    wire [31:0] sum2_w [0:3];
    wire [31:0] sum3_w [0:1];
    wire [31:0] num1_w [0:7];
    wire [31:0] num2_w [0:3];
    wire [31:0] num3_w [0:1];
    wire [31:0] sum_w,num_w;
    genvar i;
    generate
        for(i=0;i<16;i=i+1) begin: g_leaf
            assign v[i] = $signed(row_i[i*8 +: 8]);
            assign term_w[i] = weight_w[i] * i;
            assign weight_w[i] = exp_lut[delta_w[i]];
            assign delta_w[i] = ((max_w - v[i]) < 0) ? 8'd0 :
                                ((max_w - v[i]) > 255) ? 8'd255 : (max_w - v[i]);
        end
        for(i=0;i<8;i=i+1) begin: g_m1
            assign m1[i] = (v[2*i] >= v[2*i+1]) ? v[2*i] : v[2*i+1];
            assign sum1_w[i] = weight_w[2*i] + weight_w[2*i+1];
            assign num1_w[i] = term_w[2*i] + term_w[2*i+1];
        end
        for(i=0;i<4;i=i+1) begin: g_m2
            assign m2[i] = (m1[2*i] >= m1[2*i+1]) ? m1[2*i] : m1[2*i+1];
            assign sum2_w[i] = sum1_w[2*i] + sum1_w[2*i+1];
            assign num2_w[i] = num1_w[2*i] + num1_w[2*i+1];
        end
        for(i=0;i<2;i=i+1) begin: g_m3
            assign m3[i] = (m2[2*i] >= m2[2*i+1]) ? m2[2*i] : m2[2*i+1];
            assign sum3_w[i] = sum2_w[2*i] + sum2_w[2*i+1];
            assign num3_w[i] = num2_w[2*i] + num2_w[2*i+1];
        end
    endgenerate
    assign max_w = (m3[0] >= m3[1]) ? m3[0] : m3[1];
    assign sum_w = sum3_w[0] + sum3_w[1];
    assign num_w = num3_w[0] + num3_w[1];
    assign dist_o = (sum_w == 0) ? 32'd0 : ((num_w * 32'd256) / sum_w);
endmodule
