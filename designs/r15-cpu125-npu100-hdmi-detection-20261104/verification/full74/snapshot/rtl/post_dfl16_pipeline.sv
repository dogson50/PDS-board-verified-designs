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
    initial $readmemh("rtl/post/cy_exp.mem",exp_lut);
 function automatic[16:0]exp_exact(input[7:0]x);
  begin
   case(x)
    8'd0:exp_exact=17'd65536;
    8'd1:exp_exact=17'd57835;
    8'd2:exp_exact=17'd51039;
    8'd3:exp_exact=17'd45042;
    8'd4:exp_exact=17'd39750;
    8'd5:exp_exact=17'd35079;
    8'd6:exp_exact=17'd30957;
    8'd7:exp_exact=17'd27319;
    8'd8:exp_exact=17'd24109;
    8'd9:exp_exact=17'd21276;
    8'd10:exp_exact=17'd18776;
    8'd11:exp_exact=17'd16570;
    8'd12:exp_exact=17'd14623;
    8'd13:exp_exact=17'd12905;
    8'd14:exp_exact=17'd11388;
    8'd15:exp_exact=17'd10050;
    8'd16:exp_exact=17'd8869;
    8'd17:exp_exact=17'd7827;
    8'd18:exp_exact=17'd6907;
    8'd19:exp_exact=17'd6096;
    8'd20:exp_exact=17'd5380;
    8'd21:exp_exact=17'd4747;
    8'd22:exp_exact=17'd4190;
    8'd23:exp_exact=17'd3697;
    8'd24:exp_exact=17'd3263;
    8'd25:exp_exact=17'd2879;
    8'd26:exp_exact=17'd2541;
    8'd27:exp_exact=17'd2243;
    8'd28:exp_exact=17'd1979;
    8'd29:exp_exact=17'd1746;
    8'd30:exp_exact=17'd1541;
    8'd31:exp_exact=17'd1360;
    8'd32:exp_exact=17'd1200;
    8'd33:exp_exact=17'd1059;
    8'd34:exp_exact=17'd935;
    8'd35:exp_exact=17'd825;
    8'd36:exp_exact=17'd728;
    8'd37:exp_exact=17'd642;
    8'd38:exp_exact=17'd567;
    8'd39:exp_exact=17'd500;
    8'd40:exp_exact=17'd442;
    8'd41:exp_exact=17'd390;
    8'd42:exp_exact=17'd344;
    8'd43:exp_exact=17'd303;
    8'd44:exp_exact=17'd268;
    8'd45:exp_exact=17'd236;
    8'd46:exp_exact=17'd209;
    8'd47:exp_exact=17'd184;
    8'd48:exp_exact=17'd162;
    8'd49:exp_exact=17'd143;
    8'd50:exp_exact=17'd127;
    8'd51:exp_exact=17'd112;
    8'd52:exp_exact=17'd99;
    8'd53:exp_exact=17'd87;
    8'd54:exp_exact=17'd77;
    8'd55:exp_exact=17'd68;
    8'd56:exp_exact=17'd60;
    8'd57:exp_exact=17'd53;
    8'd58:exp_exact=17'd47;
    8'd59:exp_exact=17'd41;
    8'd60:exp_exact=17'd36;
    8'd61:exp_exact=17'd32;
    8'd62:exp_exact=17'd28;
    8'd63:exp_exact=17'd25;
    8'd64:exp_exact=17'd22;
    8'd65:exp_exact=17'd19;
    8'd66:exp_exact=17'd17;
    8'd67:exp_exact=17'd15;
    8'd68:exp_exact=17'd13;
    8'd69:exp_exact=17'd12;
    8'd70:exp_exact=17'd10;
    8'd71:exp_exact=17'd9;
    8'd72:exp_exact=17'd8;
    8'd73:exp_exact=17'd7;
    8'd74,8'd75:exp_exact=17'd6;
    8'd76:exp_exact=17'd5;
    8'd77,8'd78:exp_exact=17'd4;
    8'd79,8'd80,8'd81:exp_exact=17'd3;
    8'd82,8'd83,8'd84,8'd85:exp_exact=17'd2;
    8'd86,8'd87,8'd88,8'd89,8'd90,8'd91,8'd92,8'd93,8'd94:exp_exact=17'd1;
    default:exp_exact=0;
   endcase
  end
 endfunction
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
    reg [16:0] num1_r [0:7];
    reg [18:0] num2_r [0:3];
    reg [20:0] num3_r [0:1];
    reg [22:0] num4_r;
    genvar lane, pair, quad, half;
    always @(posedge clk) begin
        rows_r[0]<=row_i;rows_r[1]<=rows_r[0];
        rows_r[2]<=rows_r[1];rows_r[3]<=rows_r[2];
        max4_r <= (max3_r[0]>=max3_r[1])?max3_r[0]:max3_r[1];
        sum4_r <= {1'b0,sum3_r[0]}+{1'b0,sum3_r[1]};
        num4_r <= {2'b0,num3_r[0]}+{2'b0,num3_r[1]}+{sum3_r[1],3'b0};
    end
    generate
        for(lane=0;lane<16;lane=lane+1)begin:g_exp
            wire signed [7:0] v_w=$signed(rows_r[3][lane*8 +: 8]);
            wire signed [8:0] delta_w=$signed({max4_r[7],max4_r})-$signed({v_w[7],v_w});
            always @(posedge clk)weights_r[lane]<=exp_exact(delta_w[7:0]);
        end
        for(pair=0;pair<8;pair=pair+1)begin:g_pair
            wire signed [7:0] a_w=$signed(row_i[pair*16 +: 8]);
            wire signed [7:0] b_w=$signed(row_i[pair*16+8 +: 8]);
            // Local moment in each 2-bin group; group offsets enter at later levels.
            always @(posedge clk)begin
                max1_r[pair]<=(a_w>=b_w)?a_w:b_w;
                sum1_r[pair]<={1'b0,weights_r[2*pair]}+{1'b0,weights_r[2*pair+1]};
                num1_r[pair]<=weights_r[2*pair+1];
            end
        end
        for(quad=0;quad<4;quad=quad+1)begin:g_quad
            always @(posedge clk)begin
                max2_r[quad]<=(max1_r[2*quad]>=max1_r[2*quad+1])?max1_r[2*quad]:max1_r[2*quad+1];
                sum2_r[quad]<={1'b0,sum1_r[2*quad]}+{1'b0,sum1_r[2*quad+1]};
                num2_r[quad]<={2'b0,num1_r[2*quad]}+{2'b0,num1_r[2*quad+1]}+{sum1_r[2*quad+1],1'b0};
            end
        end
        for(half=0;half<2;half=half+1)begin:g_half
            always @(posedge clk)begin
                max3_r[half]<=(max2_r[2*half]>=max2_r[2*half+1])?max2_r[2*half]:max2_r[2*half+1];
                sum3_r[half]<={1'b0,sum2_r[2*half]}+{1'b0,sum2_r[2*half+1]};
                num3_r[half]<={2'b0,num2_r[2*half]}+{2'b0,num2_r[2*half+1]}+{sum2_r[2*half+1],2'b0};
            end
        end
    endgenerate
    // Every valid row contains a maximum, so exp(0)=65536 ensures D>=65536.
    // Invalid payload is unspecified; valid/reset/flush/tag timing is unchanged.
    // Twelve quotient bits cover every possible weighted average bin in Q8.
`ifndef SYNTHESIS
    always @(posedge clk)if(rst_n&&!flush_i&&valid_r[8])begin
        if(sum4_r<21'd65536 || sum4_r>21'd1048576 || num4_r>sum4_r*32'd15)
            $fatal(1,"DFL_REMAINDER_BOUND_PREMISE");
    end
`endif
    wire [31:0] rem_r [0:11];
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
            // Before this quotient bit: R < D*2^(12-d).
            // After it: R < D*2^(11-d) <= 2^(31-d), since D<=2^20.
            localparam integer IN_W=32-d;
            reg [IN_W-2:0] remainder_r;
            wire [IN_W:0] trial_w={1'b0,rem_in_w[IN_W-1:0]}-
                ({1'b0,{{(IN_W-21){1'b0}},den_in_w}}<<(11-d));
            wire take_w=!trial_w[IN_W];
            assign rem_r[d]={{(d+1){1'b0}},remainder_r};
            always @(posedge clk)begin
                den_r[d]<=den_in_w;
                remainder_r<=take_w?trial_w[IN_W-2:0]:rem_in_w[IN_W-2:0];
                quot_r[d]<=quot_in_w | (take_w?(12'd1<<(11-d)):12'd0);
            end
        end
    endgenerate
    assign valid_o=valid_r[20];
    assign tag_o=tags_r[20];
    assign dist_o=quot_r[11];
endmodule
