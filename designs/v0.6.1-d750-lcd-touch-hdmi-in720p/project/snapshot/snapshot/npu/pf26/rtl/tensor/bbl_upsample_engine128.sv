`timescale 1ns/1ps
// Resident PIXEL16 nearest-neighbour upsample Ball.
//
// The runtime tiles large tensors into commands.  Each command names a raster
// start coordinate and a contiguous number of output points.  Source and
// destination remain resident; no DDR round trip or preprocess-plane adapter
// is involved.
module bbl_upsample_engine128 #(
    parameter integer BANK_W = 3,
    parameter integer ADDR_W = 8
) (
    input  wire                 clk,
    input  wire                 rst_n,
    input  wire                 cmd_valid_i,
    output wire                 cmd_ready_o,
    input  wire [7:0]           cmd_tag_i,
    input  wire [BANK_W-1:0]    cmd_src_bank_i,
    input  wire [BANK_W-1:0]    cmd_dst_bank_i,
    input  wire [ADDR_W-1:0]    cmd_src_base_i,
    input  wire [ADDR_W-1:0]    cmd_dst_base_i,
    input  wire [7:0]           cmd_in_h_i,
    input  wire [7:0]           cmd_in_w_i,
    input  wire [7:0]           cmd_out_h_i,
    input  wire [7:0]           cmd_out_w_i,
    input  wire [7:0]           cmd_first_y_i,
    input  wire [7:0]           cmd_first_x_i,
    input  wire [8:0]           cmd_points_i,
    input  wire [3:0]           cmd_scale_h_i,
    input  wire [3:0]           cmd_scale_w_i,
    input  wire [4:0]           cmd_channels_i,

    output wire                 rd_valid_o,
    input  wire                 rd_ready_i,
    output wire [BANK_W-1:0]    rd_bank_o,
    output wire [ADDR_W-1:0]    rd_row_o,
    input  wire                 rd_rsp_valid_i,
    input  wire [127:0]         rd_rsp_data_i,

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
    localparam [2:0] S_IDLE=3'd0,S_INIT_DIV=3'd1,S_INIT_ROW=3'd2,
        S_READ=3'd3,S_WAIT=3'd4,S_WRITE=3'd5,S_DONE=3'd6;

    reg [2:0] state_r;
    reg [7:0] tag_r;
    reg [BANK_W-1:0] src_bank_r,dst_bank_r;
    reg [ADDR_W-1:0] src_base_r,dst_base_r;
    reg [7:0] in_h_r,in_w_r,out_h_r,out_w_r;
    reg [8:0] points_r,point_r;
    reg [3:0] scale_h_r,scale_w_r;
    reg [4:0] channels_r;
    reg [15:0] linear_r;
    // S46: dimensions and starting coordinates are 8-bit, and these counters
    // never exceed their corresponding in/out dimensions.  Keeping them at
    // 16 bits doubled the variable divide/phase logic and created the current
    // 28-level critical path.
    reg [7:0] out_y_count_r,out_x_count_r;
    reg [7:0] src_y_count_r,src_x_count_r;
    reg [15:0] src_row_base_r;
    reg [3:0] scale_y_phase_r,scale_x_phase_r;
    reg [127:0] result_r;

    // S103: the command start coordinate needs an exact quotient and remainder
    // before the first read.  A variable divider placed this calculation on a
    // 10 ns single-cycle path.  Use the existing command-accept -> S_INIT_DIV
    // cycle as a registered dual-read ROM boundary instead.  Keep initialization
    // in a readmem file: an isolated xc7a200t-2 Vivado probe proves this exact
    // 4096x12 dual-read template maps to one RAMB36E1 plus one RAMB18E1.  The
    // table covers every 8-bit coordinate and every legal 4-bit scale; scale
    // zero maps to zero defensively and remains rejected by command validation.
    (* rom_style = "block" *) reg [11:0] init_divmod_rom [0:4095];
    reg [11:0] init_divmod_y_r,init_divmod_x_r;
    initial begin
        $readmemh("rtl/tensor/bbl_upsample_divmod_rom.mem", init_divmod_rom);
    end

    wire cmd_fire_w = cmd_valid_i && cmd_ready_o;
    always @(posedge clk) begin
        if (cmd_fire_w) begin
            init_divmod_y_r <= init_divmod_rom[{cmd_scale_h_i,cmd_first_y_i}];
            init_divmod_x_r <= init_divmod_rom[{cmd_scale_w_i,cmd_first_x_i}];
        end
    end

    integer lane;
    reg [127:0] copied_w;
    always @* begin
        copied_w = 128'b0;
        for (lane=0; lane<16; lane=lane+1)
            if (lane < channels_r)
                copied_w[lane*8 +: 8] = rd_rsp_data_i[lane*8 +: 8];
    end

    assign cmd_ready_o = (state_r == S_IDLE);
    assign rd_valid_o = (state_r == S_READ);
    assign rd_bank_o = src_bank_r;
    assign rd_row_o = src_base_r + src_row_base_r[ADDR_W-1:0] +
                      src_x_count_r[ADDR_W-1:0];
    assign wr_valid_o = (state_r == S_WRITE);
    assign wr_bank_o = dst_bank_r;
    assign wr_row_o = dst_base_r + linear_r[ADDR_W-1:0];
    assign wr_data_o = result_r;
    assign wr_strb_o = 16'hffff;
    assign done_valid_o = (state_r == S_DONE);
    assign done_tag_o = tag_r;
    assign done_status_o = 2'd0;
    assign busy_o = (state_r != S_IDLE);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state_r <= S_IDLE;
            tag_r <= 0;
            src_bank_r <= 0; dst_bank_r <= 0;
            src_base_r <= 0; dst_base_r <= 0;
            in_h_r <= 0; in_w_r <= 0; out_h_r <= 0; out_w_r <= 0;
            points_r <= 0; point_r <= 0;
            scale_h_r <= 0; scale_w_r <= 0; channels_r <= 0;
            linear_r <= 0;
            out_y_count_r <= 0; out_x_count_r <= 0;
            src_y_count_r <= 0; src_x_count_r <= 0;
            src_row_base_r <= 0;
            scale_y_phase_r <= 0; scale_x_phase_r <= 0;
            result_r <= 0;
        end else begin
            case (state_r)
                S_IDLE: if (cmd_fire_w) begin
                    tag_r <= cmd_tag_i;
                    src_bank_r <= cmd_src_bank_i;
                    dst_bank_r <= cmd_dst_bank_i;
                    src_base_r <= cmd_src_base_i;
                    dst_base_r <= cmd_dst_base_i;
                    in_h_r <= cmd_in_h_i;
                    in_w_r <= cmd_in_w_i;
                    out_h_r <= cmd_out_h_i;
                    out_w_r <= cmd_out_w_i;
                    points_r <= cmd_points_i;
                    point_r <= 0;
                    scale_h_r <= cmd_scale_h_i;
                    scale_w_r <= cmd_scale_w_i;
                    channels_r <= cmd_channels_i;
                    linear_r <= cmd_first_y_i * cmd_out_w_i + cmd_first_x_i;
                    out_y_count_r <= cmd_first_y_i;
                    out_x_count_r <= cmd_first_x_i;
                    result_r <= 0;
                    state_r <= S_INIT_DIV;
                end
                S_INIT_DIV: begin
                    src_y_count_r <= init_divmod_y_r[11:4];
                    src_x_count_r <= init_divmod_x_r[11:4];
                    scale_y_phase_r <= init_divmod_y_r[3:0];
                    scale_x_phase_r <= init_divmod_x_r[3:0];
                    state_r <= S_INIT_ROW;
                end
                S_INIT_ROW: begin
                    src_row_base_r <= src_y_count_r * in_w_r;
                    state_r <= S_READ;
                end
                S_READ: if (rd_valid_o && rd_ready_i) state_r <= S_WAIT;
                S_WAIT: if (rd_rsp_valid_i) begin
                    result_r <= copied_w;
                    state_r <= S_WRITE;
                end
                S_WRITE: if (wr_valid_o && wr_ready_i) begin
                    if (point_r + 1'b1 == points_r)
                        state_r <= S_DONE;
                    else begin
                        point_r <= point_r + 1'b1;
                        linear_r <= linear_r + 1'b1;
                        if (out_x_count_r + 1'b1 == out_w_r) begin
                            out_x_count_r <= 8'b0;
                            out_y_count_r <= out_y_count_r + 1'b1;
                            src_x_count_r <= 8'b0;
                            scale_x_phase_r <= 4'b0;
                            if (scale_y_phase_r + 1'b1 == scale_h_r) begin
                                scale_y_phase_r <= 4'b0;
                                src_y_count_r <= src_y_count_r + 1'b1;
                                src_row_base_r <= src_row_base_r + in_w_r;
                            end else begin
                                scale_y_phase_r <= scale_y_phase_r + 1'b1;
                            end
                        end else begin
                            out_x_count_r <= out_x_count_r + 1'b1;
                            if (scale_x_phase_r + 1'b1 == scale_w_r) begin
                                scale_x_phase_r <= 4'b0;
                                src_x_count_r <= src_x_count_r + 1'b1;
                            end else begin
                                scale_x_phase_r <= scale_x_phase_r + 1'b1;
                            end
                        end
                        state_r <= S_READ;
                    end
                end
                S_DONE: if (done_valid_o && done_ready_i) state_r <= S_IDLE;
                default: state_r <= S_IDLE;
            endcase
        end
    end
endmodule
