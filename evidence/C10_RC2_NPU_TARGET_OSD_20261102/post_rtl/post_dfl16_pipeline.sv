`timescale 1ns/1ps
// P12: genuinely clocked 16-bin DFL pipeline, initiation interval one.
// Registered max tree (4), exp lookup (1), sum tree (4), bounded restoring
// division (12). Valid and tag traverse exactly the same 21 registers.
// Bounds follow from 16 weights in [0,65536]: sum<=1048576,
// weighted numerator<=7864320, numerator<<8<2^31, quotient<=3840.
module post_dfl16_pipeline #(parameter integer TAG_W=4) (
    input wire clk,
    input wire rst_n,
    input wire flush_i,
    input wire valid_i,
    input wire [TAG_W-1:0] tag_i,
    input wire [127:0] row_i,
    output wire valid_o,
    output wire [TAG_W-1:0] tag_o,
    output wire [11:0] dist_o
);
    (* syn_romstyle="logic" *) reg [31:0] exp_lut [0:255];
    initial $readmemh("/mnt/a/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1/rc2_video_diag_r1/rtl/post/cy_exp.mem",exp_lut);
    reg [20:0] valid_r;
    reg [TAG_W-1:0] tags_r [0:20];
    integer t;
    always @(posedge clk) begin
        if(!rst_n || flush_i) valid_r<=0;
        else valid_r<={valid_r[19:0],valid_i};
        tags_r[0]<=tag_i;
        for(t=1;t<21;t=t+1)tags_r[t]<=tags_r[t-1];
    end
    reg [127:0] rows_r [0:3];
    reg signed [7:0] max1_r [0:7];
    reg signed [7:0] max2_r [0:3];
    reg signed [7:0] max3_r [0:1];
    reg signed [7:0] max4_r;
    reg [16:0] weights_r [0:15];
    reg [17:0] sum1_r [0:7];
    reg [18:0] sum2_r [0:3];
    reg [19:0] sum3_r [0:1];
    reg [20:0] sum4_r;
    reg [22:0] num1_r [0:7];
    reg [22:0] num2_r [0:3];
    reg [22:0] num3_r [0:1];
    reg [22:0] num4_r;
    genvar lane, pair, quad, half;
    always @(posedge clk) begin
        rows_r[0]<=row_i;rows_r[1]<=rows_r[0];
        rows_r[2]<=rows_r[1];rows_r[3]<=rows_r[2];
        max4_r <= (max3_r[0]>=max3_r[1])?max3_r[0]:max3_r[1];
        sum4_r <= {1'b0,sum3_r[0]}+{1'b0,sum3_r[1]};
        num4_r <= num3_r[0]+num3_r[1];
    end
    generate
        for(lane=0;lane<16;lane=lane+1)begin:g_exp
            wire signed [7:0] v_w=$signed(rows_r[3][lane*8 +: 8]);
            wire signed [8:0] delta_w=$signed({max4_r[7],max4_r})-$signed({v_w[7],v_w});
            always @(posedge clk)weights_r[lane]<=exp_lut[delta_w[7:0]][16:0];
        end
        for(pair=0;pair<8;pair=pair+1)begin:g_pair
            wire signed [7:0] a_w=$signed(row_i[pair*16 +: 8]);
            wire signed [7:0] b_w=$signed(row_i[pair*16+8 +: 8]);
            localparam [3:0] A_BIN=2*pair;
            localparam [3:0] B_BIN=2*pair+1;
            wire [22:0] a_num_w=weights_r[2*pair]*A_BIN;
            wire [22:0] b_num_w=weights_r[2*pair+1]*B_BIN;
            always @(posedge clk)begin
                max1_r[pair]<=(a_w>=b_w)?a_w:b_w;
                sum1_r[pair]<={1'b0,weights_r[2*pair]}+{1'b0,weights_r[2*pair+1]};
                num1_r[pair]<=a_num_w+b_num_w;
            end
        end
        for(quad=0;quad<4;quad=quad+1)begin:g_quad
            always @(posedge clk)begin
                max2_r[quad]<=(max1_r[2*quad]>=max1_r[2*quad+1])?max1_r[2*quad]:max1_r[2*quad+1];
                sum2_r[quad]<={1'b0,sum1_r[2*quad]}+{1'b0,sum1_r[2*quad+1]};
                num2_r[quad]<=num1_r[2*quad]+num1_r[2*quad+1];
            end
        end
        for(half=0;half<2;half=half+1)begin:g_half
            always @(posedge clk)begin
                max3_r[half]<=(max2_r[2*half]>=max2_r[2*half+1])?max2_r[2*half]:max2_r[2*half+1];
                sum3_r[half]<={1'b0,sum2_r[2*half]}+{1'b0,sum2_r[2*half+1]};
                num3_r[half]<=num2_r[2*half]+num2_r[2*half+1];
            end
        end
    endgenerate
    // Twelve quotient bits cover every possible weighted average bin in Q8.
    reg [31:0] rem_r [0:11];
    reg [20:0] den_r [0:11];
    reg [11:0] quot_r [0:11];
    genvar d;
    generate
        for(d=0;d<12;d=d+1)begin:g_div
            wire [31:0] rem_in_w;
            wire [20:0] den_in_w;
            wire [11:0] quot_in_w;
            if(d==0)begin:g_first
                assign rem_in_w={1'b0,num4_r,8'd0};
                assign den_in_w=sum4_r;
                assign quot_in_w=0;
            end else begin:g_next
                assign rem_in_w=rem_r[d-1];
                assign den_in_w=den_r[d-1];
                assign quot_in_w=quot_r[d-1];
            end
            wire [32:0] trial_w={1'b0,rem_in_w}-({12'd0,den_in_w}<<(11-d));
            wire take_w=!trial_w[32]&&(den_in_w!=0);
            always @(posedge clk)begin
                den_r[d]<=den_in_w;
                rem_r[d]<=take_w?trial_w[31:0]:rem_in_w;
                quot_r[d]<=quot_in_w | (take_w?(12'd1<<(11-d)):12'd0);
            end
        end
    endgenerate
    assign valid_o=valid_r[20];
    assign tag_o=tags_r[20];
    assign dist_o=(den_r[11]==0)?12'd0:quot_r[11];
endmodule
