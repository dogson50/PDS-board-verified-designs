`timescale 1ns/1ps
// P10 stable 80-class sigmoid argmax; combinational, zero added cycles.
// Leaves ascend by class ID. At every pair ties choose the left subtree,
// therefore the lowest class ID wins even for an all-zero sigmoid row.
module post_class_argmax80 (
    input  wire [639:0] logits_i,
    output wire [23:0]  winner_o
);
    reg [15:0] sigmoid_lut [0:255];
    initial $readmemh("rtl/post/cy_sigmoid.mem",sigmoid_lut);
    // M50-04: canonical signed-logit representatives of the frozen sigmoid
    // table's equality classes. This is lossless ordering, not8-bit scores.
    // MSB-flipped keys sort in unsigned order; equal16-bit scores get one key.
    function automatic [7:0] score_key(input [7:0] raw);
        reg [7:0] u;
        begin
            u=raw^8'h80;
            if(u<=8'd33)       score_key=8'd0;
            else if(u<=8'd42)  score_key=8'd34;
            else if(u<=8'd46)  score_key=8'd43;
            else if(u<=8'd49)  score_key=8'd47;
            else if(u<=8'd51)  score_key=8'd50;
            else if(u==8'd54)  score_key=8'd53;
            else if(u>=8'd223) score_key=8'd223;
            else if(u>=8'd214) score_key=8'd214;
            else if(u>=8'd210) score_key=8'd210;
            else if(u>=8'd207) score_key=8'd207;
            else if(u>=8'd205) score_key=8'd205;
            else if(u==8'd203) score_key=8'd202;
            else              score_key=u;
        end
    endfunction
    wire [7:0] key_w [1:255];
    wire [7:0] class_w [1:255];
    genvar leaf, node;
    generate
        for (leaf=0; leaf<128; leaf=leaf+1) begin: g_leaf
            localparam [7:0] CLASS_ID = leaf;
            if (leaf<80) begin: g_real
                assign key_w[128+leaf] = score_key(logits_i[leaf*8 +: 8]);
            end else begin: g_pad
                assign key_w[128+leaf] = 8'd0;
            end
            assign class_w[128+leaf] = CLASS_ID;
        end
        for (node=1; node<128; node=node+1) begin: g_node
            wire take_left_w = (key_w[2*node] >= key_w[2*node+1]);
            assign key_w[node] = take_left_w ? key_w[2*node] : key_w[2*node+1];
            assign class_w[node] = take_left_w ? class_w[2*node] : class_w[2*node+1];
        end
    endgenerate
    assign winner_o = {class_w[1],sigmoid_lut[key_w[1]^8'h80]};
endmodule
