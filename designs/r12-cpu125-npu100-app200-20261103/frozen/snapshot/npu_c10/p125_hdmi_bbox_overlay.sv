`timescale 1ns/1ps
// Configure complete shadow lists over the write handshake, then commit at VS.
// Both FIFO domains must be reset together; release may be staggered.
module p125_hdmi_bbox_overlay #(
    parameter integer MAX_BOXES = 64,
    parameter integer H_ACTIVE = 1280,
    parameter integer V_ACTIVE = 720,
    parameter integer BORDER = 2,
    parameter [23:0] BOX_RGB = 24'h00ff00
)(
    input wire cfg_clk, cfg_rst_n,
    input wire cfg_valid_i,
    output wire cfg_ready_o,
    input wire [7:0] cfg_addr_i,
    input wire [31:0] cfg_data_i,
    output wire [31:0] cfg_rdata_o,
    output reg cfg_error_o,
    input wire pix_clk, pix_rst_n,
    input wire vs_i, hs_i, de_i,
    input wire [23:0] rgb_i,
    output reg vs_o, hs_o, de_o,
    output reg [23:0] rgb_o
);
    localparam integer GROUPS = (MAX_BOXES+7)/8;
    localparam integer INDEX_W = MAX_BOXES>1 ? $clog2(MAX_BOXES) : 1;
    reg [7:0] index_q;
    reg [31:0] xy0_q, xy1_q;
    wire control = cfg_addr_i == 8'h00;
    wire begin_cmd = control && cfg_data_i == 32'd1;
    wire commit_cmd = control && cfg_data_i == 32'd2;
    wire box_cmd = cfg_addr_i == 8'h10;
    wire command = begin_cmd || commit_cmd || box_cmd;
    wire fifo_ready;
    wire [1:0] op = box_cmd ? 2'd1 : (commit_cmd ? 2'd2 : 2'd0);
    wire [73:0] wr_packet = {op,index_q,xy1_q,xy0_q};
    wire packet_valid, packet_ready;
    wire [73:0] packet;
    assign cfg_ready_o = cfg_rst_n && (!command || fifo_ready);
    assign cfg_rdata_o = cfg_addr_i == 8'h00 ? {30'd0,cfg_error_o,cfg_ready_o} :
                         cfg_addr_i == 8'h04 ? {24'd0,index_q} :
                         cfg_addr_i == 8'h08 ? xy0_q :
                         cfg_addr_i == 8'h0c ? xy1_q :
                         cfg_addr_i == 8'h14 ? MAX_BOXES : 32'd0;
    always @(posedge cfg_clk or negedge cfg_rst_n) begin
        if (!cfg_rst_n) begin
            index_q <= 0; xy0_q <= 0; xy1_q <= 0; cfg_error_o <= 0;
        end else if (cfg_valid_i && cfg_ready_o) begin
            case (cfg_addr_i)
                8'h00: if (cfg_data_i == 4) cfg_error_o <= 0;
                       else if (!begin_cmd && !commit_cmd) cfg_error_o <= 1;
                8'h04: begin
                    index_q <= cfg_data_i < MAX_BOXES ? cfg_data_i[7:0] : 8'hff;
                    if (cfg_data_i >= MAX_BOXES) cfg_error_o <= 1;
                end
                8'h08: xy0_q <= cfg_data_i;
                8'h0c: xy1_q <= cfg_data_i;
                8'h10: if (index_q >= 8'(MAX_BOXES)) cfg_error_o <= 1;
                default: cfg_error_o <= 1;
            endcase
        end
    end
    axi_cdc_channel #(.WIDTH(74),.FIFO_ADDR_WIDTH(3)) config_cdc (
        .wr_clk_i(cfg_clk),.wr_rst_n_i(cfg_rst_n),
        .wr_valid_i(cfg_valid_i && command),.wr_ready_o(fifo_ready),
        .wr_payload_i(wr_packet),.rd_clk_i(pix_clk),.rd_rst_n_i(pix_rst_n),
        .rd_valid_o(packet_valid),.rd_ready_i(packet_ready),
        .rd_payload_o(packet),.rd_empty_o()
    );

    // Rectangles use half-open bounds [left,right) x [top,bottom).
    wire [11:0] left_w = packet[15:0] > 16'(H_ACTIVE) ? 12'(H_ACTIVE) : packet[11:0];
    wire [11:0] top_w = packet[31:16] > 16'(V_ACTIVE) ? 12'(V_ACTIVE) : packet[27:16];
    wire [11:0] right_w = packet[47:32] > 16'(H_ACTIVE) ? 12'(H_ACTIVE) : packet[43:32];
    wire [11:0] bottom_w = packet[63:48] > 16'(V_ACTIVE) ? 12'(V_ACTIVE) : packet[59:48];
    wire [7:0] slot_w = packet[71:64];
    wire [INDEX_W-1:0] slot_index = slot_w[INDEX_W-1:0];
    wire [1:0] op_w = packet[73:72];
    reg sealed;
    reg [MAX_BOXES-1:0] pending_valid, active_valid;
    reg [11:0] pending_l [0:MAX_BOXES-1], pending_r [0:MAX_BOXES-1];
    reg [11:0] pending_t [0:MAX_BOXES-1], pending_b [0:MAX_BOXES-1];
    reg [11:0] pending_il [0:MAX_BOXES-1], pending_ir [0:MAX_BOXES-1];
    reg [11:0] pending_it [0:MAX_BOXES-1], pending_ib [0:MAX_BOXES-1];
    reg [11:0] active_l [0:MAX_BOXES-1], active_r [0:MAX_BOXES-1];
    reg [11:0] active_t [0:MAX_BOXES-1], active_b [0:MAX_BOXES-1];
    reg [11:0] active_il [0:MAX_BOXES-1], active_ir [0:MAX_BOXES-1];
    reg [11:0] active_it [0:MAX_BOXES-1], active_ib [0:MAX_BOXES-1];
    reg vs_prev, de_prev;
    reg [11:0] x, y;
    wire frame_start = vs_i && !vs_prev;
    assign packet_ready = pix_rst_n && !sealed;
    integer k;
    always @(posedge pix_clk or negedge pix_rst_n) begin
        if (!pix_rst_n) begin
            sealed <= 0; pending_valid <= 0; active_valid <= 0;
            for (k=0;k<MAX_BOXES;k=k+1) begin
                pending_l[k]<=0; pending_r[k]<=0; pending_t[k]<=0; pending_b[k]<=0;
                pending_il[k]<=0; pending_ir[k]<=0; pending_it[k]<=0; pending_ib[k]<=0;
                active_l[k]<=0; active_r[k]<=0; active_t[k]<=0; active_b[k]<=0;
                active_il[k]<=0; active_ir[k]<=0; active_it[k]<=0; active_ib[k]<=0;
            end
        end else begin
            if (packet_valid && packet_ready) begin
                case (op_w)
                    2'd0: pending_valid <= 0;
                    2'd1: if (slot_w < 8'(MAX_BOXES)) begin
                        pending_valid[slot_index] <= left_w < right_w && top_w < bottom_w;
                        pending_l[slot_index]<=left_w; pending_r[slot_index]<=right_w;
                        pending_t[slot_index]<=top_w; pending_b[slot_index]<=bottom_w;
                        pending_il[slot_index]<=left_w+12'(BORDER);
                        pending_ir[slot_index]<=right_w<12'(BORDER) ? 12'd0 : right_w-12'(BORDER);
                        pending_it[slot_index]<=top_w+12'(BORDER);
                        pending_ib[slot_index]<=bottom_w<12'(BORDER) ? 12'd0 : bottom_w-12'(BORDER);
                    end
                    2'd2: sealed <= 1;
                    default: ;
                endcase
            end
            // A commit accepted on the VS edge deliberately waits one frame.
            if (frame_start && sealed) begin
                sealed <= 0; active_valid <= pending_valid;
                for (k=0;k<MAX_BOXES;k=k+1) begin
                    active_l[k]<=pending_l[k]; active_r[k]<=pending_r[k];
                    active_t[k]<=pending_t[k]; active_b[k]<=pending_b[k];
                    active_il[k]<=pending_il[k]; active_ir[k]<=pending_ir[k];
                    active_it[k]<=pending_it[k]; active_ib[k]<=pending_ib[k];
                end
            end
        end
    end
    always @(posedge pix_clk or negedge pix_rst_n) begin
        if (!pix_rst_n) begin vs_prev<=0; de_prev<=0; x<=0; y<=0; end
        else begin
            vs_prev<=vs_i; de_prev<=de_i;
            if (frame_start) begin x<=0; y<=0; end
            else begin
                if (de_i) x<=x+12'd1; else x<=0;
                if (!de_i && de_prev) y<=y+12'd1;
            end
        end
    end

    reg [MAX_BOXES-1:0] outer_x, outer_y, inner_x, inner_y, edge_hit;
    reg [GROUPS-1:0] group_hit;
    reg [26:0] video_pipe [0:2];
    integer b, g, lane;
    // Four registered stages: bounds, edge, groups of eight, RGB selection.
    always @(posedge pix_clk or negedge pix_rst_n) begin
        if (!pix_rst_n) begin
            outer_x<=0; outer_y<=0; inner_x<=0; inner_y<=0;
            edge_hit<=0; group_hit<=0;
            video_pipe[0]<=0; video_pipe[1]<=0; video_pipe[2]<=0;
            vs_o<=0; hs_o<=0; de_o<=0; rgb_o<=0;
        end else begin
            for (b=0;b<MAX_BOXES;b=b+1) begin
                outer_x[b]<=active_valid[b] && x>=active_l[b] && x<active_r[b];
                outer_y[b]<=y>=active_t[b] && y<active_b[b];
                inner_x[b]<=x>=active_il[b] && x<active_ir[b];
                inner_y[b]<=y>=active_it[b] && y<active_ib[b];
                edge_hit[b]<=outer_x[b] && outer_y[b] && !(inner_x[b] && inner_y[b]);
            end
            for (g=0;g<GROUPS;g=g+1) begin
                group_hit[g]<=0;
                for (lane=0;lane<8;lane=lane+1)
                    if (g*8+lane<MAX_BOXES && edge_hit[g*8+lane]) group_hit[g]<=1;
            end
            video_pipe[0]<={vs_i,hs_i,de_i,rgb_i};
            video_pipe[1]<=video_pipe[0]; video_pipe[2]<=video_pipe[1];
            {vs_o,hs_o,de_o}<=video_pipe[2][26:24];
            rgb_o<=!video_pipe[2][24] ? 24'd0 : (|group_hit ? BOX_RGB : video_pipe[2][23:0]);
        end
    end
`ifndef SYNTHESIS
    initial begin
        if (MAX_BOXES<1 || MAX_BOXES>64 || H_ACTIVE<1 || V_ACTIVE<1 ||
            H_ACTIVE>2048 || V_ACTIVE>2048 || BORDER<1 || BORDER>32)
            $fatal(1,"Unsupported bbox overlay parameters");
    end
`endif
endmodule
