`timescale 1ns/1ps
// Resident INT8 tensor Ball.
//
// S77 replaces the legacy per-row READ -> WAIT -> WRITE loop with an ordered
// streaming datapath.  Scratchpad reads are issued every cycle while credits
// are available; returned rows are transformed combinationally and buffered in
// a small result FIFO; scratchpad writes drain independently at one row/cycle.
// Descriptor semantics and arithmetic are unchanged.
module bbl_tensor_alu_engine128 #(
    parameter integer BANK_W = 3,
    parameter integer ADDR_W = 8
) (
    input  wire                 clk,
    input  wire                 rst_n,
    input  wire                 cmd_valid_i,
    output wire                 cmd_ready_o,
    input  wire [7:0]           cmd_tag_i,
    input  wire [BANK_W-1:0]    cmd_src0_bank_i,
    input  wire [BANK_W-1:0]    cmd_src1_bank_i,
    input  wire [BANK_W-1:0]    cmd_dst_bank_i,
    input  wire [ADDR_W-1:0]    cmd_src0_base_i,
    input  wire [ADDR_W-1:0]    cmd_src1_base_i,
    input  wire [ADDR_W-1:0]    cmd_dst_base_i,
    input  wire [8:0]           cmd_rows_i,
    input  wire [1:0]           cmd_mode_i,
    input  wire                 cmd_ext_i,
    input  wire [4:0]           cmd_shift_i,
    input  wire signed [7:0]    cmd_scalar_i,

    output wire                 rd0_valid_o,
    input  wire                 rd0_ready_i,
    output wire [BANK_W-1:0]    rd0_bank_o,
    output wire [ADDR_W-1:0]    rd0_row_o,
    input  wire                 rd0_rsp_valid_i,
    input  wire [127:0]         rd0_rsp_data_i,
    output wire                 rd1_valid_o,
    input  wire                 rd1_ready_i,
    output wire [BANK_W-1:0]    rd1_bank_o,
    output wire [ADDR_W-1:0]    rd1_row_o,
    input  wire                 rd1_rsp_valid_i,
    input  wire [127:0]         rd1_rsp_data_i,

    output wire                 wr_valid_o,
    input  wire                 wr_ready_i,
    output wire [BANK_W-1:0]    wr_bank_o,
    output wire [ADDR_W-1:0]    wr_row_o,
    output wire [127:0]         wr_data_o,
    output wire [15:0]          wr_strb_o,

    output wire                 done_valid_o,
    input  wire                 done_ready_i,
    output wire [7:0]           done_tag_o,
    output wire [1:0]           done_status_o,
    output wire                 busy_o
);
    localparam [1:0] MODE_COPY=2'd0,MODE_ADD=2'd1,MODE_MUL=2'd2,MODE_LEAKY=2'd3;
    localparam [1:0] S_IDLE=2'd0,S_RUN=2'd1,S_DONE=2'd2;
    localparam integer RESULT_DEPTH = 8;
    localparam integer RESULT_PTR_W = 3;
    localparam integer PRE_LANE_W = 23;
    localparam integer PRE_W = 16*PRE_LANE_W;

    reg [1:0] state_r;
    reg [7:0] tag_r;
    reg [BANK_W-1:0] src0_bank_r,src1_bank_r,dst_bank_r;
    reg [ADDR_W-1:0] src0_base_r,src1_base_r,dst_base_r;
    reg [8:0] rows_r;
    reg [1:0] mode_r;
    reg       ext_r;
    reg [4:0] shift_r;
    reg signed [7:0] scalar_r;
    reg protocol_error_r;

    reg [8:0] issue_count_r;
    reg [8:0] response_count_r;
    reg [8:0] write_count_r;
    reg [3:0] inflight_count_r;

    (* ram_style = "distributed" *) reg [127:0] result_fifo_r [0:RESULT_DEPTH-1];
    reg [RESULT_PTR_W-1:0] result_wr_ptr_r,result_rd_ptr_r;
    reg [3:0] result_count_r;
    reg compute_pipe_valid_r;
    reg [PRE_W-1:0] compute_pipe_data_r;

    wire binary_w=(mode_r==MODE_ADD)||(mode_r==MODE_MUL);
    wire [4:0] outstanding_w = {1'b0,inflight_count_r} +
        {1'b0,result_count_r} + compute_pipe_valid_r;
    wire issue_space_w = (outstanding_w < RESULT_DEPTH+1);

    wire cmd_fire_w=cmd_valid_i&&cmd_ready_o;
    wire rd_fire_w=rd0_valid_o&&rd0_ready_i&&(!binary_w||(rd1_valid_o&&rd1_ready_i));
    wire pair_rsp_w = binary_w ? (rd0_rsp_valid_i&&rd1_rsp_valid_i) : rd0_rsp_valid_i;
    wire wr_fire_w=wr_valid_o&&wr_ready_i;
    wire compute_capture_w = (state_r==S_RUN) && pair_rsp_w;
    wire result_push_w = (state_r==S_RUN) && compute_pipe_valid_r &&
        ((result_count_r < RESULT_DEPTH) || wr_fire_w);
    wire done_fire_w=done_valid_o&&done_ready_i;

    function automatic [PRE_LANE_W-1:0] lane_pre;
        input signed [7:0] a;
        input signed [7:0] b;
        input [1:0] mode;
        input       ext;
        input [4:0] shift;
        input signed [7:0] scalar;
        integer xi, hs;
        reg signed [16:0] value;
        reg signed [7:0] selected_rhs;
        reg signed [15:0] shared_product;
        reg signed [16:0] shifted_product;
        begin
            // SX07: operations are mutually exclusive, lanes are NOT serialized.
            selected_rhs = (mode==MODE_MUL) ? b : scalar;
            shared_product = a * selected_rhs;
            shifted_product = $signed({shared_product[15],shared_product}) >>> shift;
            if (ext && mode==MODE_LEAKY && scalar==0) begin
                xi = a;
                if (xi <= -48) hs = 0;
                else if (xi >= 48) hs = 16;
                else hs = ((xi + 51) * 43) >>> 8; // S59b: exact for xi=-47..47
                value = hs;
                lane_pre = {1'b0,hs[4:0],value};
            end else if (ext && mode==MODE_LEAKY && scalar==1) begin
                xi = a;
                if (xi <= -48) hs = 0;
                else if (xi >= 48) hs = 16;
                else hs = ((xi + 51) * 43) >>> 8; // S59b: exact for xi=-47..47
                value = a;
                lane_pre = {1'b1,hs[4:0],value};
            end else begin
                case(mode)
                    MODE_COPY: value=a;
                    MODE_ADD: value=a+b;
                    MODE_MUL: value=shifted_product;
                    default: begin
                        if(a<0) value=shifted_product;
                        else value=a;
                    end
                endcase
                lane_pre = {1'b0,5'b0,value};
            end
        end
    endfunction

    function automatic [7:0] lane_final;
        input [PRE_LANE_W-1:0] pre;
        reg signed [16:0] value;
        reg signed [7:0] a;
        reg signed [5:0] hs;
        begin
            value = $signed(pre[16:0]);
            if (pre[22]) begin
                a = pre[7:0];
                hs = $signed({1'b0,pre[21:17]});
                value = (a * hs) >>> 4;
            end
            if(value>127) lane_final=8'h7f;
            else if(value< -128) lane_final=8'h80;
            else lane_final=value[7:0];
        end
    endfunction

    // SX04: absorb the ROM's synchronous read in the existing compute stage.
    // Its mode tag moves only with compute_capture, just like the old payload.
    wire fixed_activation_w = ext_r && (mode_r==MODE_LEAKY) &&
                              ((scalar_r==0) || (scalar_r==1));
    reg activation_valid_pipe_r,activation_hsw_pipe_r;
    always @(posedge clk or negedge rst_n) begin
        if(!rst_n) begin activation_valid_pipe_r<=0;activation_hsw_pipe_r<=0;end
        else if(cmd_fire_w) begin activation_valid_pipe_r<=0;activation_hsw_pipe_r<=0;end
        else if(compute_capture_w) begin
            activation_valid_pipe_r<=fixed_activation_w;
            activation_hsw_pipe_r<=(scalar_r==1);
        end
    end
    wire[255:0]activation_rom_w;
    genvar pair;
    generate for(pair=0;pair<8;pair=pair+1)begin:g_activation
        tensor_exact_activation_rom u_rom(
            .clk(clk),.en_i(compute_capture_w && fixed_activation_w),
            .addr0_i(rd0_rsp_data_i[pair*16+:8]),.addr1_i(rd0_rsp_data_i[pair*16+8+:8]),
            .data0_o(activation_rom_w[pair*32+:16]),.data1_o(activation_rom_w[pair*32+16+:16]));
    end endgenerate
    wire [PRE_W-1:0] precomputed_w;
    wire [127:0] computed_w;
    genvar lane;
    generate for(lane=0;lane<16;lane=lane+1) begin: g_lane
        assign precomputed_w[lane*PRE_LANE_W +: PRE_LANE_W]=lane_pre(
            $signed(rd0_rsp_data_i[lane*8 +: 8]),
            $signed(rd1_rsp_data_i[lane*8 +: 8]),mode_r,1'b0,shift_r,scalar_r);
        assign computed_w[lane*8 +: 8]=activation_valid_pipe_r ?
            (activation_hsw_pipe_r ? activation_rom_w[lane*16+:8] :
                                    activation_rom_w[lane*16+8+:8]) :
            lane_final(compute_pipe_data_r[lane*PRE_LANE_W +: PRE_LANE_W]);
    end endgenerate

    assign cmd_ready_o=(state_r==S_IDLE);
    assign rd0_valid_o=(state_r==S_RUN)&&(issue_count_r<rows_r)&&issue_space_w;
    assign rd1_valid_o=rd0_valid_o&&binary_w;
    assign rd0_bank_o=src0_bank_r;
    assign rd1_bank_o=src1_bank_r;
    assign rd0_row_o=src0_base_r+issue_count_r[ADDR_W-1:0];
    assign rd1_row_o=src1_base_r+issue_count_r[ADDR_W-1:0];

    assign wr_valid_o=(state_r==S_RUN)&&(result_count_r!=0);
    assign wr_bank_o=dst_bank_r;
    assign wr_row_o=dst_base_r+write_count_r[ADDR_W-1:0];
    assign wr_data_o=result_fifo_r[result_rd_ptr_r];
    assign wr_strb_o=16'hffff;

    assign done_valid_o=(state_r==S_DONE);
    assign done_tag_o=tag_r;
    assign done_status_o=protocol_error_r?2'd2:2'd0;
    assign busy_o=(state_r!=S_IDLE);

    always @(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            state_r<=S_IDLE;tag_r<=0;src0_bank_r<=0;src1_bank_r<=0;dst_bank_r<=0;
            src0_base_r<=0;src1_base_r<=0;dst_base_r<=0;rows_r<=0;
            mode_r<=0;ext_r<=0;shift_r<=0;scalar_r<=0;protocol_error_r<=0;
            issue_count_r<=0;response_count_r<=0;write_count_r<=0;inflight_count_r<=0;
            result_wr_ptr_r<=0;result_rd_ptr_r<=0;result_count_r<=0;
            compute_pipe_valid_r<=0;compute_pipe_data_r<=0;
        end else begin
            case(state_r)
                S_IDLE: if(cmd_fire_w) begin
                    tag_r<=cmd_tag_i;src0_bank_r<=cmd_src0_bank_i;src1_bank_r<=cmd_src1_bank_i;
                    dst_bank_r<=cmd_dst_bank_i;src0_base_r<=cmd_src0_base_i;
                    src1_base_r<=cmd_src1_base_i;dst_base_r<=cmd_dst_base_i;
                    rows_r<=cmd_rows_i;mode_r<=cmd_mode_i;ext_r<=cmd_ext_i;
                    shift_r<=cmd_shift_i;scalar_r<=cmd_scalar_i;protocol_error_r<=0;
                    issue_count_r<=0;response_count_r<=0;write_count_r<=0;inflight_count_r<=0;
                    result_wr_ptr_r<=0;result_rd_ptr_r<=0;result_count_r<=0;
                    compute_pipe_valid_r<=0;compute_pipe_data_r<=0;
                    state_r<=(cmd_rows_i==0)?S_DONE:S_RUN;
                end

                S_RUN: begin
                    if(rd_fire_w)
                        issue_count_r<=issue_count_r+1'b1;

                    if(result_push_w) begin
                        result_wr_ptr_r<=result_wr_ptr_r+1'b1;
                    end

                    if(compute_capture_w)
                        response_count_r<=response_count_r+1'b1;

                    case({compute_capture_w,result_push_w})
                        2'b10,2'b11: begin
                            compute_pipe_valid_r<=1'b1;
                            compute_pipe_data_r<=precomputed_w;
                        end
                        2'b01: compute_pipe_valid_r<=1'b0;
                        default: compute_pipe_valid_r<=compute_pipe_valid_r;
                    endcase

                    if(wr_fire_w) begin
                        result_rd_ptr_r<=result_rd_ptr_r+1'b1;
                        write_count_r<=write_count_r+1'b1;
                        if(write_count_r+1'b1==rows_r)
                            state_r<=S_DONE;
                    end

                    case({rd_fire_w,compute_capture_w})
                        2'b10: inflight_count_r<=inflight_count_r+1'b1;
                        2'b01: inflight_count_r<=inflight_count_r-1'b1;
                        default: inflight_count_r<=inflight_count_r;
                    endcase
                    case({result_push_w,wr_fire_w})
                        2'b10: result_count_r<=result_count_r+1'b1;
                        2'b01: result_count_r<=result_count_r-1'b1;
                        default: result_count_r<=result_count_r;
                    endcase

                    if(binary_w && (rd0_rsp_valid_i^rd1_rsp_valid_i))
                        protocol_error_r<=1'b1;
                end

                S_DONE: if(done_fire_w) state_r<=S_IDLE;
                default: state_r<=S_IDLE;
            endcase
        end
    end

    always @(posedge clk) begin
        if(result_push_w)
            result_fifo_r[result_wr_ptr_r]<=computed_w;
    end

`ifndef SYNTHESIS
    always @(posedge clk) begin
        if(rst_n&&state_r==S_RUN) begin
            if(compute_capture_w&&(inflight_count_r==0))
                $fatal(1,"TENSOR response without outstanding read");
            if(result_push_w&&!wr_fire_w&&(result_count_r==RESULT_DEPTH))
                $fatal(1,"TENSOR result FIFO overflow");
            if(wr_fire_w&&(result_count_r==0))
                $fatal(1,"TENSOR result FIFO underflow");
            if(binary_w&&(rd0_rsp_valid_i!==rd1_rsp_valid_i))
                $fatal(1,"TENSOR scratchpad response pair lost atomicity");
            if(response_count_r>issue_count_r)
                $fatal(1,"TENSOR response count exceeded issued reads");
        end
    end
`endif
endmodule

// Exact fixed-point activation ROM. The two read addresses are independent;
// paired lanes share storage, not an address or a time-multiplexed port.
module tensor_exact_activation_rom(
    input wire clk,input wire en_i,input wire[7:0]addr0_i,addr1_i,
    output reg[15:0]data0_o,data1_o);
    (* syn_ramstyle="block_ram" *) reg[15:0]rom[0:255];
    initial begin
        rom[0] = 16'h0800;
        rom[1] = 16'h0800;
        rom[2] = 16'h0801;
        rom[3] = 16'h0901;
        rom[4] = 16'h0902;
        rom[5] = 16'h0902;
        rom[6] = 16'h0903;
        rom[7] = 16'h0903;
        rom[8] = 16'h0904;
        rom[9] = 16'h0a05;
        rom[10] = 16'h0a06;
        rom[11] = 16'h0a06;
        rom[12] = 16'h0a07;
        rom[13] = 16'h0a08;
        rom[14] = 16'h0a08;
        rom[15] = 16'h0b0a;
        rom[16] = 16'h0b0b;
        rom[17] = 16'h0b0b;
        rom[18] = 16'h0b0c;
        rom[19] = 16'h0b0d;
        rom[20] = 16'h0b0d;
        rom[21] = 16'h0c0f;
        rom[22] = 16'h0c10;
        rom[23] = 16'h0c11;
        rom[24] = 16'h0c12;
        rom[25] = 16'h0c12;
        rom[26] = 16'h0c13;
        rom[27] = 16'h0d15;
        rom[28] = 16'h0d16;
        rom[29] = 16'h0d17;
        rom[30] = 16'h0d18;
        rom[31] = 16'h0d19;
        rom[32] = 16'h0d1a;
        rom[33] = 16'h0e1c;
        rom[34] = 16'h0e1d;
        rom[35] = 16'h0e1e;
        rom[36] = 16'h0e1f;
        rom[37] = 16'h0e20;
        rom[38] = 16'h0e21;
        rom[39] = 16'h0f24;
        rom[40] = 16'h0f25;
        rom[41] = 16'h0f26;
        rom[42] = 16'h0f27;
        rom[43] = 16'h0f28;
        rom[44] = 16'h0f29;
        rom[45] = 16'h102d;
        rom[46] = 16'h102e;
        rom[47] = 16'h102f;
        rom[48] = 16'h1030;
        rom[49] = 16'h1031;
        rom[50] = 16'h1032;
        rom[51] = 16'h1033;
        rom[52] = 16'h1034;
        rom[53] = 16'h1035;
        rom[54] = 16'h1036;
        rom[55] = 16'h1037;
        rom[56] = 16'h1038;
        rom[57] = 16'h1039;
        rom[58] = 16'h103a;
        rom[59] = 16'h103b;
        rom[60] = 16'h103c;
        rom[61] = 16'h103d;
        rom[62] = 16'h103e;
        rom[63] = 16'h103f;
        rom[64] = 16'h1040;
        rom[65] = 16'h1041;
        rom[66] = 16'h1042;
        rom[67] = 16'h1043;
        rom[68] = 16'h1044;
        rom[69] = 16'h1045;
        rom[70] = 16'h1046;
        rom[71] = 16'h1047;
        rom[72] = 16'h1048;
        rom[73] = 16'h1049;
        rom[74] = 16'h104a;
        rom[75] = 16'h104b;
        rom[76] = 16'h104c;
        rom[77] = 16'h104d;
        rom[78] = 16'h104e;
        rom[79] = 16'h104f;
        rom[80] = 16'h1050;
        rom[81] = 16'h1051;
        rom[82] = 16'h1052;
        rom[83] = 16'h1053;
        rom[84] = 16'h1054;
        rom[85] = 16'h1055;
        rom[86] = 16'h1056;
        rom[87] = 16'h1057;
        rom[88] = 16'h1058;
        rom[89] = 16'h1059;
        rom[90] = 16'h105a;
        rom[91] = 16'h105b;
        rom[92] = 16'h105c;
        rom[93] = 16'h105d;
        rom[94] = 16'h105e;
        rom[95] = 16'h105f;
        rom[96] = 16'h1060;
        rom[97] = 16'h1061;
        rom[98] = 16'h1062;
        rom[99] = 16'h1063;
        rom[100] = 16'h1064;
        rom[101] = 16'h1065;
        rom[102] = 16'h1066;
        rom[103] = 16'h1067;
        rom[104] = 16'h1068;
        rom[105] = 16'h1069;
        rom[106] = 16'h106a;
        rom[107] = 16'h106b;
        rom[108] = 16'h106c;
        rom[109] = 16'h106d;
        rom[110] = 16'h106e;
        rom[111] = 16'h106f;
        rom[112] = 16'h1070;
        rom[113] = 16'h1071;
        rom[114] = 16'h1072;
        rom[115] = 16'h1073;
        rom[116] = 16'h1074;
        rom[117] = 16'h1075;
        rom[118] = 16'h1076;
        rom[119] = 16'h1077;
        rom[120] = 16'h1078;
        rom[121] = 16'h1079;
        rom[122] = 16'h107a;
        rom[123] = 16'h107b;
        rom[124] = 16'h107c;
        rom[125] = 16'h107d;
        rom[126] = 16'h107e;
        rom[127] = 16'h107f;
        rom[128] = 16'h0000;
        rom[129] = 16'h0000;
        rom[130] = 16'h0000;
        rom[131] = 16'h0000;
        rom[132] = 16'h0000;
        rom[133] = 16'h0000;
        rom[134] = 16'h0000;
        rom[135] = 16'h0000;
        rom[136] = 16'h0000;
        rom[137] = 16'h0000;
        rom[138] = 16'h0000;
        rom[139] = 16'h0000;
        rom[140] = 16'h0000;
        rom[141] = 16'h0000;
        rom[142] = 16'h0000;
        rom[143] = 16'h0000;
        rom[144] = 16'h0000;
        rom[145] = 16'h0000;
        rom[146] = 16'h0000;
        rom[147] = 16'h0000;
        rom[148] = 16'h0000;
        rom[149] = 16'h0000;
        rom[150] = 16'h0000;
        rom[151] = 16'h0000;
        rom[152] = 16'h0000;
        rom[153] = 16'h0000;
        rom[154] = 16'h0000;
        rom[155] = 16'h0000;
        rom[156] = 16'h0000;
        rom[157] = 16'h0000;
        rom[158] = 16'h0000;
        rom[159] = 16'h0000;
        rom[160] = 16'h0000;
        rom[161] = 16'h0000;
        rom[162] = 16'h0000;
        rom[163] = 16'h0000;
        rom[164] = 16'h0000;
        rom[165] = 16'h0000;
        rom[166] = 16'h0000;
        rom[167] = 16'h0000;
        rom[168] = 16'h0000;
        rom[169] = 16'h0000;
        rom[170] = 16'h0000;
        rom[171] = 16'h0000;
        rom[172] = 16'h0000;
        rom[173] = 16'h0000;
        rom[174] = 16'h0000;
        rom[175] = 16'h0000;
        rom[176] = 16'h0000;
        rom[177] = 16'h0000;
        rom[178] = 16'h0000;
        rom[179] = 16'h0000;
        rom[180] = 16'h0000;
        rom[181] = 16'h0000;
        rom[182] = 16'h0000;
        rom[183] = 16'h0000;
        rom[184] = 16'h0000;
        rom[185] = 16'h0000;
        rom[186] = 16'h0000;
        rom[187] = 16'h0000;
        rom[188] = 16'h0000;
        rom[189] = 16'h0000;
        rom[190] = 16'h0000;
        rom[191] = 16'h0000;
        rom[192] = 16'h0000;
        rom[193] = 16'h0000;
        rom[194] = 16'h0000;
        rom[195] = 16'h0000;
        rom[196] = 16'h0000;
        rom[197] = 16'h0000;
        rom[198] = 16'h0000;
        rom[199] = 16'h0000;
        rom[200] = 16'h0000;
        rom[201] = 16'h0000;
        rom[202] = 16'h0000;
        rom[203] = 16'h0000;
        rom[204] = 16'h0000;
        rom[205] = 16'h0000;
        rom[206] = 16'h0000;
        rom[207] = 16'h0000;
        rom[208] = 16'h0000;
        rom[209] = 16'h0000;
        rom[210] = 16'h0000;
        rom[211] = 16'h01fd;
        rom[212] = 16'h01fd;
        rom[213] = 16'h01fd;
        rom[214] = 16'h01fd;
        rom[215] = 16'h01fd;
        rom[216] = 16'h01fd;
        rom[217] = 16'h02fb;
        rom[218] = 16'h02fb;
        rom[219] = 16'h02fb;
        rom[220] = 16'h02fb;
        rom[221] = 16'h02fb;
        rom[222] = 16'h02fb;
        rom[223] = 16'h03f9;
        rom[224] = 16'h03fa;
        rom[225] = 16'h03fa;
        rom[226] = 16'h03fa;
        rom[227] = 16'h03fa;
        rom[228] = 16'h03fa;
        rom[229] = 16'h04f9;
        rom[230] = 16'h04f9;
        rom[231] = 16'h04f9;
        rom[232] = 16'h04fa;
        rom[233] = 16'h04fa;
        rom[234] = 16'h04fa;
        rom[235] = 16'h05f9;
        rom[236] = 16'h05f9;
        rom[237] = 16'h05fa;
        rom[238] = 16'h05fa;
        rom[239] = 16'h05fa;
        rom[240] = 16'h05fb;
        rom[241] = 16'h06fa;
        rom[242] = 16'h06fa;
        rom[243] = 16'h06fb;
        rom[244] = 16'h06fb;
        rom[245] = 16'h06fb;
        rom[246] = 16'h06fc;
        rom[247] = 16'h07fc;
        rom[248] = 16'h07fc;
        rom[249] = 16'h07fc;
        rom[250] = 16'h07fd;
        rom[251] = 16'h07fd;
        rom[252] = 16'h07fe;
        rom[253] = 16'h08fe;
        rom[254] = 16'h08ff;
        rom[255] = 16'h08ff;
    end
    always @(posedge clk) if(en_i) begin
        data0_o <= rom[addr0_i];
        data1_o <= rom[addr1_i];
    end
endmodule
