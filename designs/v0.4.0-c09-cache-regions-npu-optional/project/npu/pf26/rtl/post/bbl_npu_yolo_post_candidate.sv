`timescale 1ns/1ps
// P12: clocked DFL pipeline overlapped with class DMA; P10 class tree retained.
// The 64-bit DMA stream is assembled into 128-bit rows in nine live RAMs
// (four box groups and five class groups); point processing starts only
// after the synchronous RAM response is captured. The arithmetic contract
// and stable top-300/NMS ordering remain byte-exact with P05.
module npu_yolo_post_candidate #(
    parameter integer MAX_CANDIDATES = 300
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        cfg_wr_i,
    input  wire [11:0] cfg_addr_i,
    input  wire [31:0] cfg_data_i,
    input  wire [11:0] cfg_rd_addr_i,
    output reg  [31:0] cfg_rd_data_o,
    input  wire        cmd_valid_i,
    output wire        cmd_ready_o,
    output wire        done_valid_o,
    input  wire        done_ready_i,
    output wire        busy_o,
    output wire        rd_cmd_valid_o,
    input  wire        rd_cmd_ready_i,
    output wire [31:0] rd_addr_o,
    output wire [15:0] rd_bytes_o,
    input  wire        rd_valid_i,
    output wire        rd_ready_o,
    input  wire [63:0] rd_data_i,
    input  wire [7:0]  rd_keep_i,
    input  wire        rd_last_i,
    input  wire        rd_error_i
);
    localparam integer S_IDLE     = 0;
    localparam integer S_CMD      = 1;
    localparam integer S_READ     = 2;
    localparam integer S_POINT    = 3;
    localparam integer S_INSERT   = 4;
    localparam integer S_HOLD     = 5;
    localparam integer S_NMS_SCAN = 6;
    localparam integer S_NMS_PAIR = 7;
    localparam integer S_NMS_WARM = 8;
    localparam integer S_POINT_EMIT = 9;

    reg [3:0] state_r;
    reg done_r,done_sticky_r,error_r;
    reg [31:0] cycle_r,start_cycle_r,elapsed_cycle_r;

    reg [31:0] box_base_r [0:2];
    reg [31:0] cls_base_r [0:2];
    reg [31:0] hw_r       [0:2]; // {height,width}
    reg [31:0] stride_r   [0:2];
    reg [31:0] threshold_r;
    reg [8:0]  record_index_r;

    // The old byte-register arrays are deliberately removed.  Each DMA
    // group is stored as sixteen 128-bit rows so point processing consumes a
    // synchronous RAM row instead of a 256-byte variable-index mux cone.
    reg [63:0] write_low_r;
    reg [31:0] exp_lut [0:255];

    reg [1:0]  head_r;
    reg [3:0]  group_r;
    reg [10:0] tile_r;
    reg [9:0]  tile_x_r,tile_y_r;
    reg [4:0]  point_r;
    reg [8:0]  read_bytes_r;
    reg [31:0] position_count_r,total_candidates_r,checksum_r;

    // Prefetch the next point while the current point is being committed.
    // The RAM output for point p is consumed in S_POINT; during that cycle
    // the synchronous memories sample p+1, so the next S_POINT has no bubble.
    wire [3:0] tile_row_raddr_w = ((state_r == S_POINT) || (state_r == S_POINT_EMIT) || (state_r == S_INSERT)) ?
                                   (point_r[3:0] + 4'd1) : point_r[3:0];
    reg [3:0] dfl_issue_point_r;
    wire [3:0] tile_row_waddr_w = read_bytes_r[7:4];
    wire       tile_row_we_w = (state_r == S_READ) && rd_valid_i && rd_ready_o &&
                               (read_bytes_r[3:0] == 4'd8) && (rd_keep_i == 8'hff);
    wire [127:0] tile_row_wdata_w = {rd_data_i,write_low_r};
    wire [127:0] box_mem_rdata [0:3];
    wire [127:0] cls_mem_rdata [0:4];

    post_tile_ram128 #(.DEPTH(16),.ADDR_W(4)) box_ram0 (
        .clk(clk), .we_i(tile_row_we_w && (group_r == 4'd0)),
        .waddr_i(tile_row_waddr_w), .wdata_i(tile_row_wdata_w),
        .raddr_i(dfl_issue_point_r), .rdata_o(box_mem_rdata[0]));
    post_tile_ram128 #(.DEPTH(16),.ADDR_W(4)) box_ram1 (
        .clk(clk), .we_i(tile_row_we_w && (group_r == 4'd1)),
        .waddr_i(tile_row_waddr_w), .wdata_i(tile_row_wdata_w),
        .raddr_i(dfl_issue_point_r), .rdata_o(box_mem_rdata[1]));
    post_tile_ram128 #(.DEPTH(16),.ADDR_W(4)) box_ram2 (
        .clk(clk), .we_i(tile_row_we_w && (group_r == 4'd2)),
        .waddr_i(tile_row_waddr_w), .wdata_i(tile_row_wdata_w),
        .raddr_i(dfl_issue_point_r), .rdata_o(box_mem_rdata[2]));
    post_tile_ram128 #(.DEPTH(16),.ADDR_W(4)) box_ram3 (
        .clk(clk), .we_i(tile_row_we_w && (group_r == 4'd3)),
        .waddr_i(tile_row_waddr_w), .wdata_i(tile_row_wdata_w),
        .raddr_i(dfl_issue_point_r), .rdata_o(box_mem_rdata[3]));
    post_tile_ram128 #(.DEPTH(16),.ADDR_W(4)) cls_ram0 (
        .clk(clk), .we_i(tile_row_we_w && (group_r == 4'd4)),
        .waddr_i(tile_row_waddr_w), .wdata_i(tile_row_wdata_w),
        .raddr_i(tile_row_raddr_w), .rdata_o(cls_mem_rdata[0]));
    post_tile_ram128 #(.DEPTH(16),.ADDR_W(4)) cls_ram1 (
        .clk(clk), .we_i(tile_row_we_w && (group_r == 4'd5)),
        .waddr_i(tile_row_waddr_w), .wdata_i(tile_row_wdata_w),
        .raddr_i(tile_row_raddr_w), .rdata_o(cls_mem_rdata[1]));
    post_tile_ram128 #(.DEPTH(16),.ADDR_W(4)) cls_ram2 (
        .clk(clk), .we_i(tile_row_we_w && (group_r == 4'd6)),
        .waddr_i(tile_row_waddr_w), .wdata_i(tile_row_wdata_w),
        .raddr_i(tile_row_raddr_w), .rdata_o(cls_mem_rdata[2]));
    post_tile_ram128 #(.DEPTH(16),.ADDR_W(4)) cls_ram3 (
        .clk(clk), .we_i(tile_row_we_w && (group_r == 4'd7)),
        .waddr_i(tile_row_waddr_w), .wdata_i(tile_row_wdata_w),
        .raddr_i(tile_row_raddr_w), .rdata_o(cls_mem_rdata[3]));
    post_tile_ram128 #(.DEPTH(16),.ADDR_W(4)) cls_ram4 (
        .clk(clk), .we_i(tile_row_we_w && (group_r == 4'd8)),
        .waddr_i(tile_row_waddr_w), .wdata_i(tile_row_wdata_w),
        .raddr_i(tile_row_raddr_w), .rdata_o(cls_mem_rdata[4]));

    // PF20: one qualified point token. No live next-row class value is
    // consumed by emit. Geometry is the original modulo signed32 q8 result.
    reg point_valid_r,point_candidate_r,point_discard_r,point_error_r;
    reg [23:0] point_pack_r;
    reg signed [31:0] point_x1_q8_r,point_y1_q8_r,point_x2_q8_r,point_y2_q8_r;
    reg [31:0] point_anchor_r;
    reg [17:0] point_owner_r;

    reg [8:0] top_count_r,insert_index_r;
    reg signed [31:0] insert_x1_r,insert_y1_r,insert_x2_r,insert_y2_r;
    reg [15:0] insert_score_r;
    reg [7:0] insert_cls_r;
    reg [31:0] insert_anchor_r;
    reg suppressed_r [0:MAX_CANDIDATES-1];
    reg [8:0] nms_i_r,nms_j_r,nms_kept_r;
    reg [15:0] nms_pairs_r;
    reg [31:0] nms_signature_r;

    // Full-record synchronous storage. Valid bits retain the old reset and
    // cross-command visibility semantics; uninitialized payload is never reset.
    reg [MAX_CANDIDATES-1:0] cand_valid_r;
    reg [63:0] det_valid_r;
    wire cand_store_we_w=rst_n && (state_r==S_INSERT);
    wire [8:0] mmio_read_addr_w=(cfg_wr_i && cfg_addr_i==12'h650) ? cfg_data_i[8:0] : record_index_r;
    reg [8:0] primary_read_addr_w,lookahead_read_addr_w;
    // Prepare the addresses needed AFTER this edge, not the currently consumed
    // addresses. Insertion shifts downward; the existing NMS arithmetic prefix
    // still runs in SCAN / preceding PAIR with no added latency or bubble.
    always @* begin
        primary_read_addr_w=9'd0;
        lookahead_read_addr_w=9'd1;
        case(state_r)
            S_POINT_EMIT:begin
                if(point_candidate_r && !point_discard_r)
                    primary_read_addr_w=((top_count_r<MAX_CANDIDATES) ? top_count_r : (MAX_CANDIDATES-1))-1'b1;
            end
            S_INSERT:begin
                if(insert_index_r!=0 && insert_score_r>cand_prev_record_w[143:128])
                    primary_read_addr_w=insert_index_r-9'd2;
            end
            S_NMS_SCAN:begin
                primary_read_addr_w=nms_i_r;
                if(nms_i_r<top_count_r && suppressed_r[nms_i_r])primary_read_addr_w=nms_i_r+9'd1;
                lookahead_read_addr_w=nms_i_r+9'd2;
            end
            S_NMS_WARM:begin
                primary_read_addr_w=nms_i_r;
                lookahead_read_addr_w=nms_j_r+9'd2;
            end
            S_NMS_PAIR:begin
                if(nms_j_r>=top_count_r)begin
                    primary_read_addr_w=nms_i_r+9'd1;
                    lookahead_read_addr_w=nms_i_r+9'd2;
                end else begin
                    primary_read_addr_w=nms_i_r;
                    lookahead_read_addr_w=nms_j_r+9'd3;
                end
            end
            default:begin end
        endcase
    end
    wire [183:0] primary_record_q,lookahead_record_q,cand_mmio_record_q,det_mmio_record_q;
    post_record_sdp #(.DEPTH(MAX_CANDIDATES),.ADDR_W(9)) u_cand_primary(
        .clk(clk),.we_i(cand_store_we_w),.waddr_i(insert_index_r),.wdata_i(cand_store_data_w),
        .raddr_i(primary_read_addr_w),.rdata_o(primary_record_q));
    post_record_sdp #(.DEPTH(MAX_CANDIDATES),.ADDR_W(9)) u_cand_lookahead(
        .clk(clk),.we_i(cand_store_we_w),.waddr_i(insert_index_r),.wdata_i(cand_store_data_w),
        .raddr_i(lookahead_read_addr_w),.rdata_o(lookahead_record_q));
    post_record_sdp #(.DEPTH(MAX_CANDIDATES),.ADDR_W(9)) u_cand_mmio(
        .clk(clk),.we_i(cand_store_we_w),.waddr_i(insert_index_r),.wdata_i(cand_store_data_w),
        .raddr_i(mmio_read_addr_w),.rdata_o(cand_mmio_record_q));
    post_record_sdp #(.DEPTH(64),.ADDR_W(6)) u_det_mmio(
        .clk(clk),.we_i(rst_n && det_store_we_w),.waddr_i(nms_kept_r[5:0]),.wdata_i(det_store_data_w),
        .raddr_i(mmio_read_addr_w[5:0]),.rdata_o(det_mmio_record_q));
    wire [183:0] cand_prev_record_w=cand_valid_r[insert_index_r-1] ? primary_record_q : 184'd0;
    wire [183:0] cand_i_record_w=cand_valid_r[nms_i_r] ? primary_record_q : 184'd0;
    wire [8:0] nms_pref_j_w=(state_r==S_NMS_SCAN) ? (nms_i_r+9'd1) :
        (state_r==S_NMS_WARM) ? (nms_j_r+9'd1) : (nms_j_r+9'd2);
    wire [183:0] nms_pref_record_w=cand_valid_r[nms_pref_j_w] ? lookahead_record_q : 184'd0;
    // Out-of-range indices were undefined (all X) in the original arrays. Do not
    // silently alias them to an in-range record or turn that behavior into zero.
    wire [183:0] cand_mmio_record_w=(record_index_r<MAX_CANDIDATES) ? (cand_valid_r[record_index_r] ? cand_mmio_record_q : 184'd0) : {184{1'bx}};
    wire [183:0] det_mmio_record_w=(record_index_r<64) ? (det_valid_r[record_index_r] ? det_mmio_record_q : 184'd0) : {184{1'bx}};
    reg [15:0] cand_tail_score_r;
    always @(posedge clk)if(cand_store_we_w && insert_index_r==MAX_CANDIDATES-1)cand_tail_score_r<=cand_store_data_w[143:128];
    wire [15:0] cand_tail_score_w=cand_valid_r[MAX_CANDIDATES-1] ? cand_tail_score_r : 16'd0;
`ifndef SYNTHESIS
    // Verification-only raw storage observers. They create NO hardware ports.
    function automatic [183:0] cand_record;
        input integer idx;
        begin cand_record = cand_valid_r[idx] ? u_cand_primary.mem[idx] : 184'd0; end
    endfunction
    function automatic signed [31:0] cand_x1;
        input integer idx; reg [183:0] rec;
        begin rec=cand_record(idx); cand_x1=rec[31:0]; end
    endfunction
    function automatic signed [31:0] cand_y1;
        input integer idx; reg [183:0] rec;
        begin rec=cand_record(idx); cand_y1=rec[63:32]; end
    endfunction
    function automatic signed [31:0] cand_x2;
        input integer idx; reg [183:0] rec;
        begin rec=cand_record(idx); cand_x2=rec[95:64]; end
    endfunction
    function automatic signed [31:0] cand_y2;
        input integer idx; reg [183:0] rec;
        begin rec=cand_record(idx); cand_y2=rec[127:96]; end
    endfunction
    function automatic [15:0] cand_score;
        input integer idx; reg [183:0] rec;
        begin rec=cand_record(idx); cand_score=rec[143:128]; end
    endfunction
    function automatic [7:0] cand_cls;
        input integer idx; reg [183:0] rec;
        begin rec=cand_record(idx); cand_cls=rec[151:144]; end
    endfunction
    function automatic [31:0] cand_anchor;
        input integer idx; reg [183:0] rec;
        begin rec=cand_record(idx); cand_anchor=rec[183:152]; end
    endfunction
    function automatic [183:0] det_record;
        input integer idx;
        begin det_record = det_valid_r[idx] ? u_det_mmio.mem[idx] : 184'd0; end
    endfunction
    function automatic signed [31:0] det_x1_r;
        input integer idx; reg [183:0] rec;
        begin rec=det_record(idx); det_x1_r=rec[31:0]; end
    endfunction
    function automatic signed [31:0] det_y1_r;
        input integer idx; reg [183:0] rec;
        begin rec=det_record(idx); det_y1_r=rec[63:32]; end
    endfunction
    function automatic signed [31:0] det_x2_r;
        input integer idx; reg [183:0] rec;
        begin rec=det_record(idx); det_x2_r=rec[95:64]; end
    endfunction
    function automatic signed [31:0] det_y2_r;
        input integer idx; reg [183:0] rec;
        begin rec=det_record(idx); det_y2_r=rec[127:96]; end
    endfunction
    function automatic [15:0] det_score_r;
        input integer idx; reg [183:0] rec;
        begin rec=det_record(idx); det_score_r=rec[143:128]; end
    endfunction
    function automatic [7:0] det_cls_r;
        input integer idx; reg [183:0] rec;
        begin rec=det_record(idx); det_cls_r=rec[151:144]; end
    endfunction
    function automatic [31:0] det_anchor_r;
        input integer idx; reg [183:0] rec;
        begin rec=det_record(idx); det_anchor_r=rec[183:152]; end
    endfunction
`endif
    reg [183:0] cand_store_data_w;
    reg det_store_we_w;
    always @* begin
        cand_store_data_w={insert_anchor_r,insert_cls_r,insert_score_r,insert_y2_r,insert_x2_r,insert_y1_r,insert_x1_r};
        if(insert_index_r!=0 && insert_score_r>cand_prev_record_w[143:128])
            cand_store_data_w=cand_prev_record_w;
        det_store_we_w=0;
        case(state_r)
            S_NMS_SCAN:begin
                if(nms_i_r>=top_count_r)begin end
                else if(suppressed_r[nms_i_r])begin end
                else if(nms_kept_r<64)det_store_we_w=1;
            end
            default:begin end
        endcase
    end
    wire [183:0] det_store_data_w=cand_i_record_w;
    always @(posedge clk or negedge rst_n)begin
        if(!rst_n)begin cand_valid_r<=0;det_valid_r<=0;end
        else begin
            if(state_r==S_INSERT)cand_valid_r[insert_index_r]<=1;
            if(det_store_we_w)det_valid_r[nms_kept_r]<=1;
        end
    end

    integer lut_i,buf_i,buf_j;
    initial begin
        $readmemh("rtl/post/cy_exp.mem",exp_lut);
    end

    wire [15:0] cur_h_w = hw_r[head_r][31:16];
    wire [15:0] cur_w_w = hw_r[head_r][15:0];
    wire [15:0] cur_stride_w = stride_r[head_r][15:0];
    wire [15:0] cur_tiles_x_w = cur_w_w >> 2;
    wire [15:0] cur_tiles_y_w = cur_h_w >> 2;
    wire [31:0] cur_tile_total_w = cur_tiles_x_w * cur_tiles_y_w;
    wire [31:0] current_group_offset_w = (group_r < 4) ?
        (box_base_r[head_r] + group_r * cur_tile_total_w * 256 + tile_r * 256) :
        (cls_base_r[head_r] + (group_r-4) * cur_tile_total_w * 256 + tile_r * 256);

    assign cmd_ready_o = (state_r == S_IDLE) && !done_r;
    assign done_valid_o = done_r;
    assign busy_o = (state_r != S_IDLE) || done_r;
    assign rd_cmd_valid_o = (state_r == S_CMD);
    assign rd_addr_o = current_group_offset_w;
    assign rd_bytes_o = 16'd256;
    assign rd_ready_o = (state_r == S_READ);

    function automatic [7:0] row_byte;
        input [127:0] row;
        input integer idx;
        begin
            row_byte = row[idx*8 +: 8];
        end
    endfunction

    // P12 launches one synchronous box-row read per cycle after the four
    // box groups are complete. DFL pipelines drain while five class groups
    // are fetched. All four sides share the same point tag and valid schedule.
    reg dfl_issue_active_r,dfl_read_valid_r;
    reg [3:0] dfl_read_point_r;
    reg [15:0] dfl_ready_mask_r;
    reg [11:0] dfl_point0_r[0:15],dfl_point1_r[0:15];
    reg [11:0] dfl_point2_r[0:15],dfl_point3_r[0:15];
    wire [11:0] dfl_pipe0_w,dfl_pipe1_w,dfl_pipe2_w,dfl_pipe3_w;
    wire [3:0] dfl_tag0_w,dfl_tag1_w,dfl_tag2_w,dfl_tag3_w;
    wire dfl_valid0_w,dfl_valid1_w,dfl_valid2_w,dfl_valid3_w;
    wire dfl_flush_w=cmd_valid_i&&cmd_ready_o;
    post_dfl16_pipeline dfl0(.clk(clk),.rst_n(rst_n),.flush_i(dfl_flush_w),
        .valid_i(dfl_read_valid_r),.tag_i(dfl_read_point_r),.row_i(box_mem_rdata[0]),
        .valid_o(dfl_valid0_w),.tag_o(dfl_tag0_w),.dist_o(dfl_pipe0_w));
    post_dfl16_pipeline dfl1(.clk(clk),.rst_n(rst_n),.flush_i(dfl_flush_w),
        .valid_i(dfl_read_valid_r),.tag_i(dfl_read_point_r),.row_i(box_mem_rdata[1]),
        .valid_o(dfl_valid1_w),.tag_o(dfl_tag1_w),.dist_o(dfl_pipe1_w));
    post_dfl16_pipeline dfl2(.clk(clk),.rst_n(rst_n),.flush_i(dfl_flush_w),
        .valid_i(dfl_read_valid_r),.tag_i(dfl_read_point_r),.row_i(box_mem_rdata[2]),
        .valid_o(dfl_valid2_w),.tag_o(dfl_tag2_w),.dist_o(dfl_pipe2_w));
    post_dfl16_pipeline dfl3(.clk(clk),.rst_n(rst_n),.flush_i(dfl_flush_w),
        .valid_i(dfl_read_valid_r),.tag_i(dfl_read_point_r),.row_i(box_mem_rdata[3]),
        .valid_o(dfl_valid3_w),.tag_o(dfl_tag3_w),.dist_o(dfl_pipe3_w));

    always @(posedge clk or negedge rst_n)begin
        if(!rst_n)begin
            dfl_issue_active_r<=0;dfl_issue_point_r<=0;
            dfl_read_valid_r<=0;dfl_read_point_r<=0;dfl_ready_mask_r<=0;
        end else if(dfl_flush_w)begin
            dfl_issue_active_r<=0;dfl_issue_point_r<=0;
            dfl_read_valid_r<=0;dfl_read_point_r<=0;dfl_ready_mask_r<=0;
        end else begin
            dfl_read_valid_r<=dfl_issue_active_r;
            dfl_read_point_r<=dfl_issue_point_r;
            if(dfl_issue_active_r)begin
                if(dfl_issue_point_r==15)dfl_issue_active_r<=0;
                else dfl_issue_point_r<=dfl_issue_point_r+1'b1;
            end
            if((state_r==S_READ)&&rd_valid_i&&rd_ready_o&&rd_last_i&&(group_r==3))begin
                dfl_issue_active_r<=1;dfl_issue_point_r<=0;dfl_ready_mask_r<=0;
            end
            if(dfl_valid0_w)begin
                dfl_point0_r[dfl_tag0_w]<=dfl_pipe0_w;
                dfl_point1_r[dfl_tag0_w]<=dfl_pipe1_w;
                dfl_point2_r[dfl_tag0_w]<=dfl_pipe2_w;
                dfl_point3_r[dfl_tag0_w]<=dfl_pipe3_w;
                dfl_ready_mask_r[dfl_tag0_w]<=1;
            end
        end
    end
`ifndef SYNTHESIS
    always @(posedge clk)if(rst_n)begin
        if(dfl_valid0_w)begin
            assert(dfl_valid1_w&&dfl_valid2_w&&dfl_valid3_w);
            assert(dfl_tag0_w==dfl_tag1_w&&dfl_tag0_w==dfl_tag2_w&&dfl_tag0_w==dfl_tag3_w);
        end
        if(state_r==S_POINT)assert(dfl_ready_mask_r[point_r[3:0]])
            else $fatal(1,"P12_DFL_NOT_READY tile=%0d head=%0d point=%0d mask=%h",tile_r,head_r,point_r,dfl_ready_mask_r);
    end
`endif
`ifndef SYNTHESIS
    always @(posedge clk)if(rst_n && state_r==S_POINT_EMIT)begin
        if(!point_valid_r || point_owner_r!={head_r,tile_r,point_r} || point_error_r!==error_r)
            $fatal(1,"POINT_TOKEN_OWNER_ERROR");
    end
`endif
    // P10: the class winner is a balanced stable tournament, not an
    // 80-comparison serial mux cascade. No latency or FSM state is added.
    wire [23:0] class_tree_pack_w;
    post_class_argmax80 class_tree (
        .logits_i({cls_mem_rdata[4],cls_mem_rdata[3],cls_mem_rdata[2],
                   cls_mem_rdata[1],cls_mem_rdata[0]}),
        .winner_o(class_tree_pack_w));


    function automatic integer clip_pixel;
        input integer x;
        begin
            if(x<0)clip_pixel=0;else if(x>640)clip_pixel=640;else clip_pixel=x;
        end
    endfunction

    integer d0_w,d1_w,d2_w,d3_w,cx_q8_w,cy_q8_w;
    integer x1_q8_w,y1_q8_w,x2_q8_w,y2_q8_w;
    integer x1_pix_w,y1_pix_w,x2_pix_w,y2_pix_w;
    integer class_score_w,class_id_w,class_pack_w;
    reg candidate_w;
    reg [31:0] checksum_term_w;
    always @* begin
        d0_w={20'd0,dfl_point0_r[point_r[3:0]]};d1_w={20'd0,dfl_point1_r[point_r[3:0]]};
        d2_w={20'd0,dfl_point2_r[point_r[3:0]]};d3_w={20'd0,dfl_point3_r[point_r[3:0]]};
        class_pack_w=class_tree_pack_w;
        class_score_w=class_pack_w & 16'hffff;
        class_id_w=(class_pack_w >> 16) & 8'hff;
        cx_q8_w=((tile_x_r*4+(point_r%4))*cur_stride_w + cur_stride_w/2)*256;
        cy_q8_w=((tile_y_r*4+(point_r/4))*cur_stride_w + cur_stride_w/2)*256;
        x1_q8_w=cx_q8_w-d0_w*cur_stride_w;
        y1_q8_w=cy_q8_w-d1_w*cur_stride_w;
        x2_q8_w=cx_q8_w+d2_w*cur_stride_w;
        y2_q8_w=cy_q8_w+d3_w*cur_stride_w;
        x1_pix_w=clip_pixel(x1_q8_w/256);y1_pix_w=clip_pixel(y1_q8_w/256);
        x2_pix_w=clip_pixel(x2_q8_w/256);y2_pix_w=clip_pixel(y2_q8_w/256);
        candidate_w=(class_score_w>=threshold_r);
        checksum_term_w=x1_q8_w+y1_q8_w+x2_q8_w+y2_q8_w+class_score_w+class_id_w;
    end

    // Two-edge prefix: SCAN captures pair(i,i+1) widths; WARM captures
    // pair(i,i+2) widths and multiplies the first token. PAIR then retires
    // j and captures widths for j+2. Live suppression is tested at retirement.
    wire nms_pref_enable_w=(nms_pref_j_w<top_count_r)&&
        (((state_r==S_NMS_SCAN)&&(nms_i_r<top_count_r)&&!suppressed_r[nms_i_r])||
         ((state_r==S_NMS_WARM)&&(nms_i_r<top_count_r))||
         ((state_r==S_NMS_PAIR)&&(nms_i_r<top_count_r)&&(nms_j_r<top_count_r)));
    wire signed [31:0] nms_aa_pipe_r,nms_bb_pipe_r,nms_iw_pipe_r,nms_ih_pipe_r,nms_inter_pipe_r;
    wire nms_pref_valid_r,nms_class_match_r,nms_prefix_ready_w;
    wire [8:0] nms_owner_i_r,nms_owner_j_r;
    post_nms_prefix_elastic u_nms_prefix_elastic(
        .clk(clk),.rst_n(rst_n),.valid_i(nms_pref_enable_w),.ready_i(1'b1),
        .ready_o(nms_prefix_ready_w),.valid_o(nms_pref_valid_r),
        .ax1(cand_i_record_w[31:0]),.ay1(cand_i_record_w[63:32]),
        .ax2(cand_i_record_w[95:64]),.ay2(cand_i_record_w[127:96]),
        .bx1(nms_pref_record_w[31:0]),.by1(nms_pref_record_w[63:32]),
        .bx2(nms_pref_record_w[95:64]),.by2(nms_pref_record_w[127:96]),
        .owner_i(nms_i_r),.owner_j(nms_pref_j_w),
        .class_match_i(cand_i_record_w[151:144]==nms_pref_record_w[151:144]),
        .aa(nms_aa_pipe_r),.bb(nms_bb_pipe_r),.iw(nms_iw_pipe_r),.ih(nms_ih_pipe_r),
        .inter(nms_inter_pipe_r),.owner_i_o(nms_owner_i_r),.owner_j_o(nms_owner_j_r),
        .class_match_o(nms_class_match_r));
    wire signed [31:0] nms_den_calc_w;
    wire nms_suppress_calc_w;
    post_nms_pair_suffix u_nms_pair_suffix(.aa(nms_aa_pipe_r),.bb(nms_bb_pipe_r),
        .inter(nms_inter_pipe_r),.den(nms_den_calc_w),.suppress(nms_suppress_calc_w));
    integer nms_aa_w,nms_bb_w,nms_iw_w,nms_ih_w,nms_inter_w,nms_den_w;
    reg nms_compare_w,nms_suppress_w;
    always @* begin
        nms_compare_w=0;nms_suppress_w=0;nms_aa_w=0;nms_bb_w=0;nms_iw_w=0;nms_ih_w=0;nms_inter_w=0;nms_den_w=1;
        if(state_r==S_NMS_PAIR&&nms_pref_valid_r&&nms_owner_i_r==nms_i_r&&nms_owner_j_r==nms_j_r&&nms_i_r<top_count_r&&nms_j_r<top_count_r)begin
            if(!suppressed_r[nms_j_r]&&nms_class_match_r)begin
                nms_compare_w=1;
                nms_aa_w=nms_aa_pipe_r;nms_bb_w=nms_bb_pipe_r;
                nms_iw_w=nms_iw_pipe_r;nms_ih_w=nms_ih_pipe_r;
                nms_inter_w=nms_inter_pipe_r;nms_den_w=nms_den_calc_w;
                nms_suppress_w=nms_suppress_calc_w;
            end
        end
    end

    wire last_point_w=(point_r==15);
    wire last_tile_w=(tile_r+1>=cur_tile_total_w);
    wire last_head_w=(head_r==2);

    task automatic advance_after_point;
        begin
            if(!last_point_w)begin
                point_r<=point_r+1'b1;state_r<=S_POINT;
            end else if(!last_tile_w)begin
                point_r<=0;tile_r<=tile_r+1'b1;group_r<=0;
                if(tile_x_r+1>=cur_tiles_x_w)begin tile_x_r<=0;tile_y_r<=tile_y_r+1'b1;end
                else tile_x_r<=tile_x_r+1'b1;
                state_r<=S_CMD;
            end else if(!last_head_w)begin
                head_r<=head_r+1'b1;tile_r<=0;tile_x_r<=0;tile_y_r<=0;group_r<=0;point_r<=0;
                state_r<=S_CMD;
            end else begin
                nms_i_r<=0;nms_j_r<=0;nms_kept_r<=0;nms_pairs_r<=0;nms_signature_r<=32'h811c9dc5;
                state_r<=S_NMS_SCAN;
            end
        end
    endtask

    integer k;
    always @(posedge clk or negedge rst_n) begin
        if(!rst_n)begin
            state_r<=S_IDLE;done_r<=0;done_sticky_r<=0;error_r<=0;cycle_r<=0;start_cycle_r<=0;elapsed_cycle_r<=0;
            head_r<=0;group_r<=0;tile_r<=0;tile_x_r<=0;tile_y_r<=0;point_r<=0;read_bytes_r<=0;
            write_low_r<=0;
            point_valid_r<=0;point_candidate_r<=0;point_discard_r<=0;point_error_r<=0;
            point_pack_r<=0;point_x1_q8_r<=0;point_y1_q8_r<=0;point_x2_q8_r<=0;point_y2_q8_r<=0;
            point_anchor_r<=0;point_owner_r<=0;
            position_count_r<=0;total_candidates_r<=0;checksum_r<=0;top_count_r<=0;record_index_r<=0;
            threshold_r<=32'd26214;
            for(k=0;k<3;k=k+1)begin box_base_r[k]<=0;cls_base_r[k]<=0;hw_r[k]<=0;stride_r[k]<=0;end
            for(k=0;k<MAX_CANDIDATES;k=k+1)suppressed_r[k]<=0;
        end else begin
            cycle_r<=cycle_r+1'b1;
            if(cfg_wr_i&&(!busy_o||cfg_addr_i==12'h650))begin
                case(cfg_addr_i)
                    12'h604: begin if(cfg_data_i[1])begin done_sticky_r<=0;error_r<=0;end end
                    12'h610:box_base_r[0]<=cfg_data_i;12'h614:cls_base_r[0]<=cfg_data_i;12'h618:hw_r[0]<=cfg_data_i;12'h61c:stride_r[0]<=cfg_data_i;
                    12'h620:box_base_r[1]<=cfg_data_i;12'h624:cls_base_r[1]<=cfg_data_i;12'h628:hw_r[1]<=cfg_data_i;12'h62c:stride_r[1]<=cfg_data_i;
                    12'h630:box_base_r[2]<=cfg_data_i;12'h634:cls_base_r[2]<=cfg_data_i;12'h638:hw_r[2]<=cfg_data_i;12'h63c:stride_r[2]<=cfg_data_i;
                    12'h640:threshold_r<=cfg_data_i;
                    12'h650:record_index_r<=cfg_data_i[8:0];
                    default:begin end
                endcase
            end
            if(done_r&&done_ready_i)begin done_r<=0;state_r<=S_IDLE;end
            if(cmd_valid_i&&cmd_ready_o)begin
                state_r<=S_CMD;done_r<=0;done_sticky_r<=0;error_r<=0;start_cycle_r<=cycle_r;
                head_r<=0;group_r<=0;tile_r<=0;tile_x_r<=0;tile_y_r<=0;point_r<=0;read_bytes_r<=0;
                position_count_r<=0;total_candidates_r<=0;checksum_r<=0;top_count_r<=0;
                point_valid_r<=0;
                // Per-command suppression belongs to this accepted NMS job.
                for(k=0;k<MAX_CANDIDATES;k=k+1)suppressed_r[k]<=0;
            end
            case(state_r)
                S_CMD:begin
                    if(rd_cmd_valid_o&&rd_cmd_ready_i)begin read_bytes_r<=0;state_r<=S_READ;end
                end
                S_READ:begin
                    if(rd_error_i)error_r<=1;
                    if(rd_valid_i&&rd_ready_o)begin
                        if(read_bytes_r[3:0] == 4'd0) begin
                            write_low_r<=rd_data_i;
                        end
                        if(rd_last_i)begin
                            read_bytes_r<=0;
                            if(group_r<8)begin group_r<=group_r+1'b1;state_r<=S_CMD;end
                            else begin group_r<=0;point_r<=0;state_r<=S_POINT;end
                        end else read_bytes_r<=read_bytes_r+8;
                    end
                end
                S_POINT:begin
                    // Keep public counters/checksum at the original event.
                    position_count_r<=position_count_r+1'b1;
                    checksum_r<=checksum_r^checksum_term_w;
                    if(candidate_w)total_candidates_r<=total_candidates_r+1'b1;
                    point_valid_r<=1;point_pack_r<=class_tree_pack_w;
                    point_candidate_r<=candidate_w;
                    point_discard_r<=(top_count_r==MAX_CANDIDATES && class_score_w<=cand_tail_score_w);
                    point_x1_q8_r<=x1_q8_w;point_y1_q8_r<=y1_q8_w;
                    point_x2_q8_r<=x2_q8_w;point_y2_q8_r<=y2_q8_w;
                    point_anchor_r<=((head_r==0)?0:((head_r==1)?6400:8000))+((tile_y_r*4+(point_r/4))*cur_w_w)+(tile_x_r*4)+(point_r%4);
                    point_owner_r<={head_r,tile_r,point_r};point_error_r<=error_r;
                    state_r<=S_POINT_EMIT;
                end
                S_POINT_EMIT:begin
                    point_valid_r<=0;
                    if(point_valid_r && point_candidate_r)begin
                        insert_x1_r<=clip_pixel(point_x1_q8_r/256);insert_y1_r<=clip_pixel(point_y1_q8_r/256);
                        insert_x2_r<=clip_pixel(point_x2_q8_r/256);insert_y2_r<=clip_pixel(point_y2_q8_r/256);
                        insert_score_r<=point_pack_r[15:0];insert_cls_r<=point_pack_r[23:16];insert_anchor_r<=point_anchor_r;
                        if(point_discard_r)advance_after_point();
                        else begin
                            if(top_count_r<MAX_CANDIDATES)insert_index_r<=top_count_r;else insert_index_r<=MAX_CANDIDATES-1;
                            state_r<=S_INSERT;
                        end
                    end else advance_after_point();
                end
                S_INSERT:begin
                    if(insert_index_r!=0 && insert_score_r>cand_prev_record_w[143:128])begin
                        insert_index_r<=insert_index_r-1'b1;
                    end else begin
                        if(top_count_r<MAX_CANDIDATES)top_count_r<=top_count_r+1'b1;
                        advance_after_point();
                    end
                end
                S_NMS_SCAN:begin
                    if(nms_i_r>=top_count_r)begin elapsed_cycle_r<=cycle_r-start_cycle_r;state_r<=S_HOLD;done_r<=1;done_sticky_r<=1;end
                    else if(suppressed_r[nms_i_r])nms_i_r<=nms_i_r+1'b1;
                    else begin
                        nms_kept_r<=nms_kept_r+1'b1;nms_signature_r<=(nms_signature_r^cand_i_record_w[183:152])*32'h01000193;nms_j_r<=nms_i_r+1'b1;state_r<=S_NMS_WARM;
                    end
                end
                S_NMS_WARM:begin state_r<=S_NMS_PAIR;end
                S_NMS_PAIR:begin
                    if(nms_j_r>=top_count_r)begin nms_i_r<=nms_i_r+1'b1;state_r<=S_NMS_SCAN;end
                    else begin if(nms_compare_w)nms_pairs_r<=nms_pairs_r+1'b1;if(nms_suppress_w)suppressed_r[nms_j_r]<=1; nms_j_r<=nms_j_r+1'b1;end
                end
                default:begin end
            endcase
        end
    end

    always @* begin
        cfg_rd_data_o=0;
        case(cfg_rd_addr_i)
            12'h600:cfg_rd_data_o={15'd0,total_candidates_r[8:0],top_count_r[8:0],error_r,done_sticky_r,busy_o};
            12'h604:cfg_rd_data_o=position_count_r;
            12'h608:cfg_rd_data_o=total_candidates_r;
            12'h60c:cfg_rd_data_o=checksum_r;
            12'h610:cfg_rd_data_o=box_base_r[0];12'h614:cfg_rd_data_o=cls_base_r[0];12'h618:cfg_rd_data_o=hw_r[0];12'h61c:cfg_rd_data_o=stride_r[0];
            12'h620:cfg_rd_data_o=box_base_r[1];12'h624:cfg_rd_data_o=cls_base_r[1];12'h628:cfg_rd_data_o=hw_r[1];12'h62c:cfg_rd_data_o=stride_r[1];
            12'h630:cfg_rd_data_o=box_base_r[2];12'h634:cfg_rd_data_o=cls_base_r[2];12'h638:cfg_rd_data_o=hw_r[2];12'h63c:cfg_rd_data_o=stride_r[2];
            12'h640:cfg_rd_data_o=threshold_r;
            12'h650:cfg_rd_data_o={23'd0,record_index_r};
            12'h654:cfg_rd_data_o=cand_mmio_record_w[31:0];
            12'h658:cfg_rd_data_o=cand_mmio_record_w[63:32];
            12'h65c:cfg_rd_data_o=cand_mmio_record_w[95:64];
            12'h660:cfg_rd_data_o=cand_mmio_record_w[127:96];
            12'h664:cfg_rd_data_o={cand_mmio_record_w[151:144],cand_mmio_record_w[143:128]};
            12'h668:cfg_rd_data_o=cand_mmio_record_w[183:152];
            12'h670:cfg_rd_data_o=elapsed_cycle_r;
            12'h674:cfg_rd_data_o={{23'd0,top_count_r}};
            12'h678:cfg_rd_data_o=total_candidates_r;
            12'h67c:cfg_rd_data_o=checksum_r;
            12'h680:cfg_rd_data_o={23'd0,nms_kept_r};
            12'h684:cfg_rd_data_o=det_mmio_record_w[31:0];
            12'h688:cfg_rd_data_o=det_mmio_record_w[63:32];
            12'h68c:cfg_rd_data_o=det_mmio_record_w[95:64];
            12'h690:cfg_rd_data_o=det_mmio_record_w[127:96];
            12'h694:cfg_rd_data_o={8'd0,det_mmio_record_w[151:144],det_mmio_record_w[143:128]};
            12'h698:cfg_rd_data_o=det_mmio_record_w[183:152];
            12'h69c:cfg_rd_data_o={16'd0,nms_pairs_r};
            12'h6a0:cfg_rd_data_o=nms_signature_r;
            default:cfg_rd_data_o=0;
        endcase
    end
endmodule


// Deliberate combinational synthesis boundary. This is not a new pipeline stage.
// ADS UG990102, printed p100: hard retains hierarchy with constant propagation.
module post_nms_pair_arith(
    input wire signed [31:0] ax1,ay1,ax2,ay2,bx1,by1,bx2,by2,
    output reg signed [31:0] aa,bb,iw,ih,inter,den,
    output reg suppress
) /* synthesis syn_hier = "hard" */;
    always @* begin
        aa=(ax2-ax1)*(ay2-ay1);
        bb=(bx2-bx1)*(by2-by1);
        iw=(ax2<bx2?ax2:bx2)-(ax1>bx1?ax1:bx1);
        ih=(ay2<by2?ay2:by2)-(ay1>by1?ay1:by1);
        if(iw<0)iw=0;
        if(ih<0)ih=0;
        inter=iw*ih;den=aa+bb-inter;
        suppress=0;
        if(den>0&&inter*100>den*45)suppress=1;
    end
endmodule

// Prefix uses the original expression sizes: each signed arithmetic value is32bit,
// with modulo2^32 product/difference semantics including pathological signed cases.
module post_nms_pair_prefix(
    input wire signed [31:0] ax1,ay1,ax2,ay2,bx1,by1,bx2,by2,
    output reg signed [31:0] aa,bb,iw,ih,inter
) /* synthesis syn_hier = "hard" */;
    always @* begin
        aa=(ax2-ax1)*(ay2-ay1);
        bb=(bx2-bx1)*(by2-by1);
        iw=(ax2<bx2?ax2:bx2)-(ax1>bx1?ax1:bx1);
        ih=(ay2<by2?ay2:by2)-(ay1>by1?ay1:by1);
        if(iw<0)iw=0;
        if(ih<0)ih=0;
        inter=iw*ih;
    end
endmodule
module post_nms_pair_suffix(
    input wire signed [31:0] aa,bb,inter,
    output wire signed [31:0] den,
    output wire suppress
) /* synthesis syn_hier = "hard" */;
    wire signed [31:0] lhs=inter*32'sd100;
    wire signed [31:0] rhs=den*32'sd45;
    assign den=aa+bb-inter;
    assign suppress=(den>0)&&(lhs>rhs);
endmodule

// Identical-clock SDP contract: registered read returns the logical memory AFTER
// this edge. Cross-port same-address writes NEVER enable the read port; payload
// forwarding explicitly supplies the new word. No primitive collision behavior
// or READ_BEFORE_WRITE cross-port assumption is used.
module post_record_sdp #(
    parameter integer DEPTH=300, ADDR_W=9
)(input wire clk,input wire we_i,input wire[ADDR_W-1:0]waddr_i,
  input wire[183:0]wdata_i,input wire[ADDR_W-1:0]raddr_i,
  output wire[183:0]rdata_o);
    (* syn_ramstyle="block_ram" *) reg [183:0] mem[0:DEPTH-1];
    reg [183:0] ram_q,forward_data_r;
    reg forward_r;
    wire collision_w=we_i && (waddr_i==raddr_i);
    always @(posedge clk)begin
        if(we_i)mem[waddr_i]<=wdata_i;
        if(!collision_w)ram_q<=mem[raddr_i];
        forward_r<=collision_w;
        if(collision_w)forward_data_r<=wdata_i;
    end
    assign rdata_o=forward_r ? forward_data_r : ram_q;
endmodule

module post_nms_prefix_elastic(
    input wire clk,rst_n,valid_i,ready_i,
    output wire ready_o,valid_o,
    input wire signed [31:0] ax1,ay1,ax2,ay2,bx1,by1,bx2,by2,
    input wire [8:0] owner_i,owner_j,
    input wire class_match_i,
    output wire signed [31:0] aa,bb,iw,ih,inter,
    output wire [8:0] owner_i_o,owner_j_o,
    output wire class_match_o
);
    wire signed [31:0] aw_w=ax2-ax1,ah_w=ay2-ay1,bw_w=bx2-bx1,bh_w=by2-by1;
    wire signed [31:0] raw_iw_w=(ax2<bx2?ax2:bx2)-(ax1>bx1?ax1:bx1);
    wire signed [31:0] raw_ih_w=(ay2<by2?ay2:by2)-(ay1>by1?ay1:by1);
    wire signed [31:0] clamp_iw_w=raw_iw_w<0?32'sd0:raw_iw_w;
    wire signed [31:0] clamp_ih_w=raw_ih_w<0?32'sd0:raw_ih_w;
    reg v1_r,v2_r;
    reg signed [31:0] aw_r,ah_r,bw_r,bh_r,iw1_r,ih1_r;
    reg signed [31:0] aa2_r,bb2_r,iw2_r,ih2_r,inter2_r;
    reg [8:0] owner_i1_r,owner_j1_r,owner_i2_r,owner_j2_r;
    reg class1_r,class2_r;
    wire stage2_ready_w=!v2_r||ready_i;
    assign ready_o=!v1_r||stage2_ready_w;
    assign valid_o=v2_r;
    assign aa=aa2_r;assign bb=bb2_r;assign iw=iw2_r;assign ih=ih2_r;assign inter=inter2_r;
    assign owner_i_o=owner_i2_r;assign owner_j_o=owner_j2_r;assign class_match_o=class2_r;
    always @(posedge clk or negedge rst_n)begin
        if(!rst_n)begin
            v1_r<=0;v2_r<=0;
            aw_r<=0;ah_r<=0;bw_r<=0;bh_r<=0;iw1_r<=0;ih1_r<=0;
            aa2_r<=0;bb2_r<=0;iw2_r<=0;ih2_r<=0;inter2_r<=0;
            owner_i1_r<=0;owner_j1_r<=0;owner_i2_r<=0;owner_j2_r<=0;class1_r<=0;class2_r<=0;
        end else begin
            if(stage2_ready_w)begin
                v2_r<=v1_r;
                if(v1_r)begin
                    aa2_r<=aw_r*ah_r;bb2_r<=bw_r*bh_r;
                    iw2_r<=iw1_r;ih2_r<=ih1_r;inter2_r<=iw1_r*ih1_r;
                    owner_i2_r<=owner_i1_r;owner_j2_r<=owner_j1_r;class2_r<=class1_r;
                end
            end
            if(ready_o)begin
                v1_r<=valid_i;
                if(valid_i)begin
                    aw_r<=aw_w;ah_r<=ah_w;bw_r<=bw_w;bh_r<=bh_w;
                    iw1_r<=clamp_iw_w;ih1_r<=clamp_ih_w;
                    owner_i1_r<=owner_i;owner_j1_r<=owner_j;class1_r<=class_match_i;
                end
            end
        end
    end
endmodule
