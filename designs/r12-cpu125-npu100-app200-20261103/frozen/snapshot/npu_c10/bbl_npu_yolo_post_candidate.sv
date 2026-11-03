`timescale 1ns/1ps
// P12: clocked DFL pipeline overlapped with class DMA; P10 class tree retained.
// The 64-bit DMA stream is assembled into 128-bit rows in nine live RAMs
// (four box groups and five class groups); point processing starts only
// after the synchronous RAM response is captured. The arithmetic contract
// and stable top-300/NMS ordering remain byte-exact with P05.
module npu_yolo_post_candidate #(
    parameter integer MAX_CANDIDATES = 300, EXTERNAL_CAND_MMIO = 0
) (
    output wire post_page_we,output wire[8:0]post_page_wa,post_page_ra,
    output wire[95:0]post_page_wd,input wire[95:0]post_page_rd,
    input  wire [2:0]  head_ready_i,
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
    // Derived configuration changes on the same accepted HW write edge.
    reg [27:0] tile_total_r [0:2];
    wire [27:0] cfg_tile_total_w=cfg_data_i[31:18]*cfg_data_i[15:2];
    reg [31:0] stride_r   [0:2];
    reg [31:0] threshold_r;
    reg [8:0]  record_index_r;

    // The old byte-register arrays are deliberately removed.  Each DMA
    // group is stored as sixteen 128-bit rows so point processing consumes a
    // synchronous RAM row instead of a 256-byte variable-index mux cone.
    reg [63:0] write_low_r;
    (* syn_romstyle="logic" *) reg [31:0] exp_lut [0:255];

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
    wire [MAX_CANDIDATES-1:0] suppressed_r;
    reg [8:0] nms_i_r,nms_j_r,nms_kept_r;
    reg [15:0] nms_pairs_r;
    reg [31:0] nms_signature_r;
    // SCAN holds the XOR; the already existing WARM cycle commits its product.
    // Both signature and pending deliberately retain their values across reset,
    // as the old signature did. MMIO remains cycle-exact, even if reset aborts
    // WARM. The next real NMS job initializes both at its original boundary.
    reg nms_signature_pending_r;
    // Exact modulo-2^32 FNV constant product: 0x01000193.
    // Compress shifted partials before one carry-propagating addition.
    wire[31:0]fnv_x=nms_signature_r;
    wire [31:0] nms_signature_product_w=(fnv_x<<9)-(fnv_x<<7)+(fnv_x<<4)+(fnv_x<<1)+fnv_x+(fnv_x<<24);
    wire [31:0] nms_signature_visible_w=nms_signature_pending_r ?
        nms_signature_product_w : nms_signature_r;

    // Full-record synchronous storage. Valid bits retain the old reset and
    // cross-command visibility semantics; uninitialized payload is never reset.
    wire [MAX_CANDIDATES-1:0] cand_valid_r;
    wire [63:0] det_valid_r;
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
    post_record_sdp #(.COMPACT_COORDS(1),.DEPTH(MAX_CANDIDATES),.ADDR_W(9)) u_cand_primary(
        .clk(clk),.we_i(cand_store_we_w),.waddr_i(insert_index_r),.wdata_i(cand_store_data_w),
        .raddr_i(primary_read_addr_w),.rdata_o(primary_record_q));
    post_record_sdp #(.COMPACT_COORDS(1),.DEPTH(MAX_CANDIDATES),.ADDR_W(9)) u_cand_lookahead(
        .clk(clk),.we_i(cand_store_we_w),.waddr_i(insert_index_r),.wdata_i(cand_store_data_w),
        .raddr_i(lookahead_read_addr_w),.rdata_o(lookahead_record_q));
    assign post_page_we=EXTERNAL_CAND_MMIO&&cand_store_we_w;
    assign post_page_wa=insert_index_r;
    assign post_page_ra=mmio_read_addr_w;
    assign post_page_wd={cand_store_data_w[183:128],cand_store_data_w[105:96],
        cand_store_data_w[73:64],cand_store_data_w[41:32],cand_store_data_w[9:0]};
    if(EXTERNAL_CAND_MMIO)begin:external_mmio_record
        reg forward_r;reg[95:0]forward_data;
        wire collision=post_page_we&&(post_page_wa==post_page_ra);
        wire[95:0]value=forward_r?forward_data:post_page_rd;
        always@(posedge clk)begin
            forward_r<=collision;
            if(collision)forward_data<=post_page_wd;
        end
        assign cand_mmio_record_q={value[95:40],22'd0,value[39:30],
            22'd0,value[29:20],22'd0,value[19:10],22'd0,value[9:0]};
    end else begin:internal_mmio_record
    post_record_sdp #(.COMPACT_COORDS(1),.DEPTH(MAX_CANDIDATES),.ADDR_W(9)) u_cand_mmio(
        .clk(clk),.we_i(cand_store_we_w),.waddr_i(insert_index_r),.wdata_i(cand_store_data_w),
        .raddr_i(mmio_read_addr_w),.rdata_o(cand_mmio_record_q));
    end
    post_record_sdp #(.COMPACT_COORDS(1),.DEPTH(64),.ADDR_W(6)) u_det_mmio(
        .clk(clk),.we_i(rst_n && det_store_we_w),.waddr_i(nms_kept_r[5:0]),.wdata_i(det_store_data_w),
        .raddr_i(mmio_read_addr_w[5:0]),.rdata_o(det_mmio_record_q));
    wire [183:0] cand_prev_record_w=cand_valid_r[insert_index_r-1] ? primary_record_q : 184'd0;
    wire [183:0] cand_i_record_w=cand_valid_r[nms_i_r] ? primary_record_q : 184'd0;
    wire [8:0] nms_pref_j_w=(state_r==S_NMS_SCAN) ? (nms_i_r+9'd1) :
        (state_r==S_NMS_WARM) ? (nms_j_r+9'd1) : (nms_j_r+9'd2);
    // Every admitted NMS token addresses a committed record below top_count_r.
    // Keep MMIO/insertion visibility masks; the elastic valid qualifies these data.
    wire [183:0] nms_pref_record_w=lookahead_record_q;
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
        begin cand_record = cand_valid_r[idx] ? u_cand_primary.expand_record(u_cand_primary.large_storage.impl.mem[idx]) : 184'd0; end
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
        begin det_record = det_valid_r[idx] ? u_det_mmio.expand_record(u_det_mmio.small_storage.impl.mem[idx]) : 184'd0; end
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
    for(genvar g=0;g<(MAX_CANDIDATES+32-1)/32;g++)begin:valid_cand_valid_r_words
        localparam VW=(MAX_CANDIDATES-g*32<32)?MAX_CANDIDATES-g*32:32;
        logic[VW-1:0]stored;
        wire hit=((insert_index_r)>>5)==g;
        wire[VW-1:0]bit_mask=VW'(1)<<((insert_index_r)&31);
        always_ff@(posedge clk or negedge rst_n)begin
            if(!rst_n)stored<=0;
            else if((state_r==S_INSERT)&&hit)stored<=stored|bit_mask;
        end
        assign cand_valid_r[g*32+:VW]=stored;
    end
    for(genvar g=0;g<(64+32-1)/32;g++)begin:valid_det_valid_r_words
        localparam VW=(64-g*32<32)?64-g*32:32;
        logic[VW-1:0]stored;
        wire hit=((nms_kept_r)>>5)==g;
        wire[VW-1:0]bit_mask=VW'(1)<<((nms_kept_r)&31);
        always_ff@(posedge clk or negedge rst_n)begin
            if(!rst_n)stored<=0;
            else if((det_store_we_w)&&hit)stored<=stored|bit_mask;
        end
        assign det_valid_r[g*32+:VW]=stored;
    end

    // Each word shares its original command-clear and qualified set event.
    // All bits still clear/set on the same edge; read-index semantics are unchanged.
    wire suppression_clear_w=cmd_valid_i&&cmd_ready_o;
    wire suppression_set_w=(state_r==S_NMS_PAIR)&&(nms_j_r<top_count_r)&&nms_suppress_w;
    for(genvar sw=0;sw<(MAX_CANDIDATES+31)/32;sw++)begin:suppression_words
        localparam SW=(MAX_CANDIDATES-sw*32<32)?MAX_CANDIDATES-sw*32:32;
        reg [SW-1:0] stored;
        wire hit=(nms_j_r[8:5]==sw);
        wire [SW-1:0] bit_mask=SW'(1)<<nms_j_r[4:0];
        always @(posedge clk or negedge rst_n)begin
            if(!rst_n)stored<=0;
            else if(suppression_clear_w)stored<=0;
            else if(suppression_set_w&&hit)stored<=stored|bit_mask;
        end
        assign suppressed_r[sw*32+:SW]=stored;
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
    wire [31:0] cur_tile_total_w = {4'd0,tile_total_r[head_r]};
    // S17_SHARED_ADDRESS: exact32-bit modular address; no cycle change.
    wire [31:0] address_base_w=(group_r<4)?box_base_r[head_r]:cls_base_r[head_r];
    wire [31:0] address_group_w=(group_r<4)?{28'd0,group_r}:({28'd0,group_r}-32'd4);
    wire [31:0] address_product_w={21'd0,tile_r}*((group_r<4)?32'd4:32'd5);
    wire [31:0] current_group_offset_w = address_base_w+((address_product_w+address_group_w)<<8);

    assign cmd_ready_o = (state_r == S_IDLE) && !done_r;
    assign done_valid_o = done_r;
    assign busy_o = (state_r != S_IDLE) || done_r;
    assign rd_cmd_valid_o = (state_r == S_CMD) && head_ready_i[head_r];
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

    // One exact21-stage II1 DFL pipeline issues all64 side/point rows
    // during the unchanged five class-group DMA reads. The public point
    // scheduler never stalls for this sharing; readiness is checked below.
    reg dfl_issue_active_r,dfl_read_valid_r;
    reg [3:0] dfl_read_point_r;
    reg [1:0] dfl_issue_side_r,dfl_read_side_r;
    reg [15:0] dfl_ready_mask_r;
    (* syn_ramstyle="lut_ram" *) reg [11:0] dfl_point0_r[0:15],dfl_point1_r[0:15];
    (* syn_ramstyle="lut_ram" *) reg [11:0] dfl_point2_r[0:15],dfl_point3_r[0:15];
    wire dfl_valid_w;wire[5:0]dfl_tag_w;wire[11:0]dfl_dist_w;
    wire[3:0]dfl_return_point=dfl_tag_w[5:2];
    wire[1:0]dfl_return_side=dfl_tag_w[1:0];
    wire dfl_flush_w=cmd_valid_i&&cmd_ready_o;
    // DFL completes during the five class DMA groups. Prepare geometry before
    // the unchanged S_POINT edge; valid and point ownership travel together.
    (* syn_ramstyle="lut_ram" *) reg [31:0] checksum_geometry_r[0:15];
    reg [15:0] checksum_geometry_ready_r;
    reg checksum_geo_valid_r;
    reg [3:0] checksum_geo_point_r;
    reg signed [23:0] checksum_geo_coefficient_r;
    reg [15:0] checksum_geo_stride_r;
    wire[15:0]return_x_sum={6'd0,tile_x_r}+{12'd0,dfl_return_point};
    wire[15:0]return_x=return_x_sum>=cur_w_w?return_x_sum-cur_w_w:return_x_sum;
    wire[15:0]return_y={6'd0,tile_y_r}+16'(return_x_sum>=cur_w_w);
    wire [13:0] checksum_return_center_w=14'(return_x+return_y);
    wire signed [23:0] checksum_return_coefficient_w=
        $signed({1'b0,checksum_return_center_w,9'b0})+
        $signed({12'd0,dfl_point2_r[dfl_return_point]})+$signed({12'd0,dfl_dist_w})-
        $signed({12'd0,dfl_point0_r[dfl_return_point]})-$signed({12'd0,dfl_point1_r[dfl_return_point]});
    wire [31:0] checksum_return_product_w=checksum_geo_coefficient_r*$signed({1'b0,checksum_geo_stride_r});
    wire [31:0] checksum_return_geometry_w=checksum_return_product_w+{7'd0,checksum_geo_stride_r[15:1],10'b0};
    always @(posedge clk or negedge rst_n)begin
        if(!rst_n)begin
            checksum_geo_valid_r<=0;checksum_geometry_ready_r<=0;
            checksum_geo_point_r<=0;checksum_geo_coefficient_r<=0;checksum_geo_stride_r<=0;
        end else if(dfl_flush_w)begin
            checksum_geo_valid_r<=0;checksum_geometry_ready_r<=0;
        end else begin
            checksum_geo_valid_r<=dfl_valid_w&&(dfl_return_side==3);
            if((state_r==S_READ)&&rd_valid_i&&rd_ready_o&&rd_last_i&&(group_r==3))
                checksum_geometry_ready_r<=0;
            if(dfl_valid_w&&(dfl_return_side==3))begin
                checksum_geo_point_r<=dfl_return_point;
                checksum_geo_coefficient_r<=checksum_return_coefficient_w;
                checksum_geo_stride_r<=cur_stride_w;
            end
            if(checksum_geo_valid_r)begin
                checksum_geometry_r[checksum_geo_point_r]<=checksum_return_geometry_w;
                checksum_geometry_ready_r[checksum_geo_point_r]<=1;
            end
        end
    end
`ifndef SYNTHESIS
    always @(posedge clk)if(rst_n&&state_r==S_POINT)begin
        if(!checksum_geometry_ready_r[point_r[3:0]])
            $fatal(1,"Post geometry was not ready at the original point edge");
        if(checksum_geometry_r[point_r[3:0]]!==(x1_q8_w+y1_q8_w+x2_q8_w+y2_q8_w))
            $fatal(1,"Post geometry owner/value mismatch");
    end
`endif
    post_dfl16_pipeline #(.TAG_W(6)) dfl_shared(
        .clk(clk),.rst_n(rst_n),.flush_i(dfl_flush_w),
        .valid_i(dfl_read_valid_r),.tag_i({dfl_read_point_r,dfl_read_side_r}),
        .row_i(box_mem_rdata[dfl_read_side_r]),
        .valid_o(dfl_valid_w),.tag_o(dfl_tag_w),.dist_o(dfl_dist_w));
    always @(posedge clk or negedge rst_n)begin
        if(!rst_n)begin
            dfl_issue_active_r<=0;dfl_issue_point_r<=0;dfl_issue_side_r<=0;
            dfl_read_valid_r<=0;dfl_read_point_r<=0;dfl_read_side_r<=0;dfl_ready_mask_r<=0;
        end else if(dfl_flush_w)begin
            dfl_issue_active_r<=0;dfl_issue_point_r<=0;dfl_issue_side_r<=0;
            dfl_read_valid_r<=0;dfl_read_point_r<=0;dfl_read_side_r<=0;dfl_ready_mask_r<=0;
        end else begin
            dfl_read_valid_r<=dfl_issue_active_r;
            dfl_read_point_r<=dfl_issue_point_r;dfl_read_side_r<=dfl_issue_side_r;
            if(dfl_issue_active_r)begin
                dfl_issue_side_r<=dfl_issue_side_r+1'b1;
                if(dfl_issue_side_r==3)begin
                    if(dfl_issue_point_r==15)dfl_issue_active_r<=0;
                    else dfl_issue_point_r<=dfl_issue_point_r+1'b1;
                end
            end
            if((state_r==S_READ)&&rd_valid_i&&rd_ready_o&&rd_last_i&&(group_r==3))begin
                dfl_issue_active_r<=1;dfl_issue_point_r<=0;dfl_issue_side_r<=0;dfl_ready_mask_r<=0;
            end
            if(dfl_valid_w)begin
                case(dfl_return_side)
                    0:dfl_point0_r[dfl_return_point]<=dfl_dist_w;
                    1:dfl_point1_r[dfl_return_point]<=dfl_dist_w;
                    2:dfl_point2_r[dfl_return_point]<=dfl_dist_w;
                    3:begin dfl_point3_r[dfl_return_point]<=dfl_dist_w;dfl_ready_mask_r[dfl_return_point]<=1;end
                endcase
            end
        end
    end
`ifndef SYNTHESIS
    reg[3:0]area290_dfl_sides[0:15];integer area290_dfl_ready_cycle[0:15];
    integer area290_dfl_min_slack,area290_dfl_point_count,area290_dfl_result_count;
    always@(posedge clk)begin
        if(!rst_n||dfl_flush_w)begin
            area290_dfl_min_slack<=32'h7fffffff;area290_dfl_point_count<=0;area290_dfl_result_count<=0;
            for(integer p=0;p<16;p++)begin area290_dfl_sides[p]<=0;area290_dfl_ready_cycle[p]<=0;end
        end else begin
            if((state_r==S_READ)&&rd_valid_i&&rd_ready_o&&rd_last_i&&(group_r==3))
                for(integer p=0;p<16;p++)area290_dfl_sides[p]<=0;
            if(dfl_valid_w)begin
                if(area290_dfl_sides[dfl_return_point][dfl_return_side])$fatal(1,"AREA290 duplicate DFL point/side return");
                if(dfl_return_side!=0&&!area290_dfl_sides[dfl_return_point][dfl_return_side-1])$fatal(1,"AREA290 DFL return ordering");
                area290_dfl_sides[dfl_return_point][dfl_return_side]<=1;
                area290_dfl_result_count<=area290_dfl_result_count+1;
                if(dfl_return_side==3)area290_dfl_ready_cycle[dfl_return_point]<=int'(cycle_r);
            end
            if(state_r==S_POINT)begin
                if(!dfl_ready_mask_r[point_r[3:0]]||area290_dfl_sides[point_r[3:0]]!=4'hf)
                    $fatal(1,"AREA290_DFL_NOT_READY tile=%0d head=%0d point=%0d",tile_r,head_r,point_r);
                area290_dfl_point_count<=area290_dfl_point_count+1;
                if(int'(cycle_r)-area290_dfl_ready_cycle[point_r[3:0]]<area290_dfl_min_slack)
                    area290_dfl_min_slack<=int'(cycle_r)-area290_dfl_ready_cycle[point_r[3:0]];
            end
            if(done_r&&done_ready_i)$display("AREA290_DFL_SHARING pipelines=1 points=%0d results=%0d min_ready_slack=%0d",area290_dfl_point_count,area290_dfl_result_count,area290_dfl_min_slack);
        end
    end
`endif
`ifndef SYNTHESIS
    always @(posedge clk)if(rst_n && state_r==S_POINT_EMIT)begin
        if(!point_valid_r || point_owner_r!={head_r,tile_r,point_r} || point_error_r!==error_r)
            $fatal(1,"POINT_TOKEN_OWNER_ERROR");
    end
`endif
    // A stable eight-class tournament consumes each actual64-bit class
    // beat. Sixteen finite point winners accumulate the ten class chunks.
    // Strict greater-than merges preserve the earliest class on score ties.
    reg [15:0] stream_sigmoid_lut [0:255];
    initial $readmemh("rtl/post/cy_sigmoid.mem",stream_sigmoid_lut);
function automatic [7:0] stream_score_key(input [7:0] raw);
 reg[7:0]u;
 begin
 u=raw^8'h80;
 stream_score_key[0]=u[0]^((256'h555555552aa9480000000000000000000000000000000000004952aaaaaaaaaa>>u)&1'b1);
 stream_score_key[1]=u[1]^((256'h33333333333340000000000000000000000000000000000000433330cccccccc>>u)&1'b1);
 stream_score_key[2]=u[2]^((256'h0f0f0f0f0f33000000000000000000000000000000000000000370f0f0f0f0f0>>u)&1'b1);
 stream_score_key[3]=u[3]^((256'h00ff00ff7f0300000000000000000000000000000000000000030700ff00ff00>>u)&1'b1);
 stream_score_key[4]=u[4]^((256'h0000ffff000300000000000000000000000000000000000000030000ffff0000>>u)&1'b1);
 stream_score_key[5]=u[5]^((256'hffffffff00000000000000000000000000000000000000000000000300000000>>u)&1'b1);
 stream_score_key[6]=u[6]^((256'h0000000000000000000000000000000000000000000000000000000000000000>>u)&1'b1);
 stream_score_key[7]=u[7]^((256'h0000000000000000000000000000000000000000000000000000000000000000>>u)&1'b1);
 end
 endfunction
    (* syn_ramstyle="lut_ram" *)reg [15:0] stream_best [0:15];
    reg [15:0] stream_best_q;
    wire stream_class_take=rst_n&&(state_r==S_READ)&&group_r>=4&&group_r<=8&&
                           rd_valid_i&&rd_ready_o&&(rd_keep_i==8'hff);
    wire [3:0] stream_point=read_bytes_r[7:4];
    wire stream_first=group_r==4&&read_bytes_r[3:0]==0;
    wire [7:0] stream_class_base=8'((group_r-4)*16)+(read_bytes_r[3]?8'd8:8'd0);
    wire [15:0] stream_old=stream_best[stream_point];
    wire[7:0]stream_keys[1:15],stream_classes[1:15];
    for(genvar cl=0;cl<8;cl=cl+1)begin:stream_class_leaf
        assign stream_keys[8+cl]=stream_score_key(rd_data_i[cl*8+:8]);
        assign stream_classes[8+cl]={stream_class_base[7:3],3'(cl)};
    end
    for(genvar cn=1;cn<8;cn=cn+1)begin:stream_class_node
        wire left_wins=stream_keys[2*cn]>=stream_keys[2*cn+1];
        assign stream_keys[cn]=left_wins?stream_keys[2*cn]:stream_keys[2*cn+1];
        assign stream_classes[cn]=left_wins?stream_classes[2*cn]:stream_classes[2*cn+1];
    end
    wire[7:0]stream_local_key=stream_keys[1],stream_local_class=stream_classes[1];
    always @(posedge clk)begin
        if(stream_class_take&&(stream_first||stream_local_key>stream_old[7:0]))
            stream_best[stream_point]<={stream_local_class,stream_local_key};
        // Use the identical original class-row prefetch address and edge.
        stream_best_q<=stream_best[tile_row_raddr_w];
    end
    wire [23:0] class_tree_pack_w={stream_best_q[15:8],stream_sigmoid_lut[stream_best_q[7:0]^8'h80]};

    // DFL results precede S_POINT by the existing class-DMA window.
    // Carry side/point/stride with the coefficient; one product serves all sides.
    (* syn_ramstyle="lut_ram" *) reg[31:0]prepared_x1[0:15],prepared_y1[0:15],prepared_x2[0:15],prepared_y2[0:15];
    reg[15:0]prepared_ready;
    reg prepared_valid;
    reg[3:0]prepared_point;
    reg[1:0]prepared_side;
    reg signed[25:0]prepared_coefficient;
    reg[15:0]prepared_stride;
    wire[15:0]prepared_axis=dfl_return_side[0]?return_y:return_x;
    wire signed[25:0]prepared_center=$signed({2'd0,prepared_axis,8'd0});
    wire signed[25:0]prepared_distance=$signed({14'd0,dfl_dist_w});
    wire signed[25:0]prepared_next_coefficient=dfl_return_side[1]?
        prepared_center+prepared_distance:prepared_center-prepared_distance;
    wire signed[31:0]prepared_product=prepared_coefficient*$signed({1'b0,prepared_stride});
    wire[31:0]prepared_coordinate=prepared_product+
        {9'd0,prepared_stride[15:1],8'd0};
    always@(posedge clk or negedge rst_n)begin
        if(!rst_n)begin
            prepared_valid<=0;prepared_ready<=0;prepared_point<=0;prepared_side<=0;
            prepared_coefficient<=0;prepared_stride<=0;
        end else if(dfl_flush_w)begin prepared_valid<=0;prepared_ready<=0;end
        else begin
            prepared_valid<=dfl_valid_w;
            if(state_r==S_READ&&rd_valid_i&&rd_ready_o&&rd_last_i&&group_r==3)prepared_ready<=0;
            if(dfl_valid_w)begin
                prepared_coefficient<=prepared_next_coefficient;prepared_stride<=cur_stride_w;
                prepared_point<=dfl_return_point;prepared_side<=dfl_return_side;
            end
            if(prepared_valid)case(prepared_side)
                0:prepared_x1[prepared_point]<=prepared_coordinate;
                1:prepared_y1[prepared_point]<=prepared_coordinate;
                2:prepared_x2[prepared_point]<=prepared_coordinate;
                3:begin prepared_y2[prepared_point]<=prepared_coordinate;prepared_ready[prepared_point]<=1;end
            endcase
        end
    end
`ifndef SYNTHESIS
    reg[12:0]prepared_owner[0:15];
    always@(posedge clk)if(rst_n&&!dfl_flush_w&&prepared_valid&&prepared_side==3)
        prepared_owner[prepared_point]<={head_r,tile_r};
    wire[31:0]oracle_x1=cx_q8_w-d0_w*cur_stride_w,oracle_y1=cy_q8_w-d1_w*cur_stride_w;
    wire[31:0]oracle_x2=cx_q8_w+d2_w*cur_stride_w,oracle_y2=cy_q8_w+d3_w*cur_stride_w;
    always@(posedge clk)if(rst_n&&state_r==S_POINT)begin
        if(!prepared_ready[point_r[3:0]]||prepared_owner[point_r[3:0]]!={head_r,tile_r})
            $fatal(1,"P121_GEOMETRY_OWNER_OR_READY");
        if({x1_q8_w,y1_q8_w,x2_q8_w,y2_q8_w}!=={oracle_x1,oracle_y1,oracle_x2,oracle_y2})
            $fatal(1,"P121_GEOMETRY_NUMERIC point=%0d actual=%h/%h/%h/%h expected=%h/%h/%h/%h",
                point_r,x1_q8_w,y1_q8_w,x2_q8_w,y2_q8_w,oracle_x1,oracle_y1,oracle_x2,oracle_y2);
    end
`endif
    // Exact for every signed32 input, including integer overflow upstream:
    // clip(trunc(q8/256),0,640). Negative quotients always clip to zero,
    // so their division correction is unnecessary. Positive values use bits.
    wire[15:0]point_x_sum_w={6'd0,tile_x_r}+{11'd0,point_r};
    wire[15:0]point_x_w=point_x_sum_w>=cur_w_w?point_x_sum_w-cur_w_w:point_x_sum_w;
    wire[15:0]point_y_w={6'd0,tile_y_r}+16'(point_x_sum_w>=cur_w_w);
    function automatic integer clip_q8_pixel;
        input integer q8;
        begin
            if(q8<0)clip_q8_pixel=0;
            else if(q8>=163840)clip_q8_pixel=640;
            else clip_q8_pixel={22'd0,q8[17:8]};
        end
    endfunction

    integer d0_w,d1_w,d2_w,d3_w,cx_q8_w,cy_q8_w;
    integer x1_q8_w,y1_q8_w,x2_q8_w,y2_q8_w;
    integer x1_pix_w,y1_pix_w,x2_pix_w,y2_pix_w;
    integer class_score_w,class_id_w,class_pack_w;
    reg candidate_w;
    wire [31:0] checksum_term_w=checksum_geometry_r[point_r[3:0]]+class_score_w+class_id_w;
    always @* begin
        d0_w={20'd0,dfl_point0_r[point_r[3:0]]};d1_w={20'd0,dfl_point1_r[point_r[3:0]]};
        d2_w={20'd0,dfl_point2_r[point_r[3:0]]};d3_w={20'd0,dfl_point3_r[point_r[3:0]]};
        class_pack_w=class_tree_pack_w;
        class_score_w=class_pack_w & 16'hffff;
        class_id_w=(class_pack_w >> 16) & 8'hff;
        cx_q8_w=((point_x_w)*cur_stride_w + cur_stride_w/2)*256;
        cy_q8_w=((point_y_w)*cur_stride_w + cur_stride_w/2)*256;
        x1_q8_w=prepared_x1[point_r[3:0]];
        y1_q8_w=prepared_y1[point_r[3:0]];
        x2_q8_w=prepared_x2[point_r[3:0]];
        y2_q8_w=prepared_y2[point_r[3:0]];
        x1_pix_w=clip_q8_pixel(x1_q8_w);y1_pix_w=clip_q8_pixel(y1_q8_w);
        x2_pix_w=clip_q8_pixel(x2_q8_w);y2_pix_w=clip_q8_pixel(y2_q8_w);
        candidate_w=(class_score_w>=threshold_r);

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
        .ax1(primary_record_q[31:0]),.ay1(primary_record_q[63:32]),
        .ax2(primary_record_q[95:64]),.ay2(primary_record_q[127:96]),
        .bx1(nms_pref_record_w[31:0]),.by1(nms_pref_record_w[63:32]),
        .bx2(nms_pref_record_w[95:64]),.by2(nms_pref_record_w[127:96]),
        .owner_i(nms_i_r),.owner_j(nms_pref_j_w),
        .class_match_i(primary_record_q[151:144]==nms_pref_record_w[151:144]),
        .aa(nms_aa_pipe_r),.bb(nms_bb_pipe_r),.iw(nms_iw_pipe_r),.ih(nms_ih_pipe_r),
        .inter(nms_inter_pipe_r),.owner_i_o(nms_owner_i_r),.owner_j_o(nms_owner_j_r),
        .class_match_o(nms_class_match_r));
`ifndef SYNTHESIS
    always @(posedge clk)if(rst_n&&nms_pref_enable_w)begin
        if(!cand_valid_r[nms_i_r]||!cand_valid_r[nms_pref_j_w])
            $fatal(1,"NMS accepted a record that was not committed");
    end
`endif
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
                if({6'd0,tile_x_r}+16'd16>=cur_w_w)begin tile_x_r<=10'({6'd0,tile_x_r}+16'd16-cur_w_w);tile_y_r<=tile_y_r+1'b1;end
                else tile_x_r<=tile_x_r+10'd16;
                state_r<=S_CMD;
            end else if(!last_head_w)begin
                head_r<=head_r+1'b1;tile_r<=0;tile_x_r<=0;tile_y_r<=0;group_r<=0;point_r<=0;
                state_r<=S_CMD;
            end else begin
                nms_i_r<=0;nms_j_r<=0;nms_kept_r<=0;nms_pairs_r<=0;nms_signature_r<=32'h811c9dc5;nms_signature_pending_r<=0;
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
            for(k=0;k<3;k=k+1)begin box_base_r[k]<=0;cls_base_r[k]<=0;hw_r[k]<=0;tile_total_r[k]<=0;stride_r[k]<=0;end
            
        end else begin
            cycle_r<=cycle_r+1'b1;
            if(cfg_wr_i&&(!busy_o||cfg_addr_i==12'h650))begin
                case(cfg_addr_i)
                    12'h604: begin if(cfg_data_i[1])begin done_sticky_r<=0;error_r<=0;end end
                    12'h610:box_base_r[0]<=cfg_data_i;12'h614:cls_base_r[0]<=cfg_data_i;12'h618:begin hw_r[0]<=cfg_data_i;tile_total_r[0]<=cfg_tile_total_w;end 12'h61c:stride_r[0]<=cfg_data_i;
                    12'h620:box_base_r[1]<=cfg_data_i;12'h624:cls_base_r[1]<=cfg_data_i;12'h628:begin hw_r[1]<=cfg_data_i;tile_total_r[1]<=cfg_tile_total_w;end 12'h62c:stride_r[1]<=cfg_data_i;
                    12'h630:box_base_r[2]<=cfg_data_i;12'h634:cls_base_r[2]<=cfg_data_i;12'h638:begin hw_r[2]<=cfg_data_i;tile_total_r[2]<=cfg_tile_total_w;end 12'h63c:stride_r[2]<=cfg_data_i;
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
                    point_anchor_r<=((head_r==0)?0:((head_r==1)?6400:8000))+(point_y_w*cur_w_w)+point_x_w;
                    point_owner_r<={head_r,tile_r,point_r};point_error_r<=error_r;
                    state_r<=S_POINT_EMIT;
                end
                S_POINT_EMIT:begin
                    point_valid_r<=0;
                    if(point_valid_r && point_candidate_r)begin
                        insert_x1_r<=clip_q8_pixel(point_x1_q8_r);insert_y1_r<=clip_q8_pixel(point_y1_q8_r);
                        insert_x2_r<=clip_q8_pixel(point_x2_q8_r);insert_y2_r<=clip_q8_pixel(point_y2_q8_r);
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
                        nms_kept_r<=nms_kept_r+1'b1;nms_signature_r<=nms_signature_r^cand_i_record_w[183:152];nms_signature_pending_r<=1;nms_j_r<=nms_i_r+1'b1;state_r<=S_NMS_WARM;
                    end
                end
                S_NMS_WARM:begin nms_signature_r<=nms_signature_product_w;nms_signature_pending_r<=0;state_r<=S_NMS_PAIR;end
                S_NMS_PAIR:begin
                    if(nms_j_r>=top_count_r)begin nms_i_r<=nms_i_r+1'b1;state_r<=S_NMS_SCAN;end
                    else begin if(nms_compare_w)nms_pairs_r<=nms_pairs_r+1'b1;nms_j_r<=nms_j_r+1'b1;end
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
            12'h6a0:cfg_rd_data_o=nms_signature_visible_w;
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
    // Production coordinates are clipped to0..640. Signed area sum fits21;
    // 29*I and 9*(A+B) fit24 unsigned when den>0. No new pipeline state.
    wire signed [20:0] area_sum=$signed({aa[19],aa[19:0]})+$signed({bb[19],bb[19:0]});
    wire [21:0] sx={{1{area_sum[20]}},area_sum};
    wire [21:0] ix={2'd0,inter[19:0]};
    wire [21:0] den_minus_one=sx+~ix;
    wire [21:0] den22=den_minus_one+22'd1;
    assign den={{10{den22[21]}},den22};
    wire [23:0] ip={4'd0,inter[19:0]};
    wire [23:0] sp={{3{area_sum[20]}},area_sum};
    wire [23:0] times29=(ip<<5)-(ip<<1)-ip;
    wire [23:0] times9=(sp<<3)+sp;
    // A positive denominator implies area_sum>I>=0, so the second
    // comparison is unsigned on two non-overflowing positive products.
    assign suppress=(!den_minus_one[21])&&(times29>times9);
`ifndef SYNTHESIS
    always @* begin
      if(aa < -409600 || aa > 409600 || bb < -409600 || bb > 409600 || inter < 0 || inter > 409600)
        $fatal(1,"NMS bounded arithmetic premise violated");
    end
`endif
endmodule

// Identical-clock SDP contract: registered read returns the logical memory AFTER
// this edge. Cross-port same-address writes NEVER enable the read port; payload
// forwarding explicitly supplies the new word. No primitive collision behavior
// or READ_BEFORE_WRITE cross-port assumption is used.
module post_record_sdp #(
    parameter integer DEPTH=300, ADDR_W=9, COMPACT_COORDS=0
)(input wire clk,input wire we_i,input wire[ADDR_W-1:0]waddr_i,
  input wire[183:0]wdata_i,input wire[ADDR_W-1:0]raddr_i,
  output wire[183:0]rdata_o);
 localparam integer DATA_W=COMPACT_COORDS ? 96 : 184;
 wire [DATA_W-1:0] stored_w,stored_q;
 // Preserve anchor32/class8/score16. Four production coordinates are0..640.
 // Packing and zero expansion are wires; storage latency is unchanged.
 function automatic [183:0] expand_record;
  input [DATA_W-1:0] value;
  begin
   if(COMPACT_COORDS)expand_record={value[95:40],22'd0,value[39:30],
       22'd0,value[29:20],22'd0,value[19:10],22'd0,value[9:0]};
   else expand_record=value;
  end
 endfunction
 generate if(COMPACT_COORDS)begin:compact_format
  assign stored_w={wdata_i[183:128],wdata_i[105:96],wdata_i[73:64],
                   wdata_i[41:32],wdata_i[9:0]};
`ifndef SYNTHESIS
  always @(posedge clk)if(we_i)begin
   if(wdata_i[31:0]>640 || wdata_i[63:32]>640 ||
      wdata_i[95:64]>640 || wdata_i[127:96]>640)
    $fatal(1,"POST_RECORD_COORDINATE_CONTRACT");
  end
`endif
 end else begin:full_format
  assign stored_w=wdata_i;
 end endgenerate
 assign rdata_o=expand_record(stored_q);
 if(DEPTH<=64)begin:small_storage
  post_record_sdp_lut #(.DEPTH(DEPTH),.ADDR_W(ADDR_W),.DATA_W(DATA_W)) impl(
   .clk(clk),.we_i(we_i),.waddr_i(waddr_i),.wdata_i(stored_w),
   .raddr_i(raddr_i),.rdata_o(stored_q));
 end else begin:large_storage
  post_record_sdp_block #(.DEPTH(DEPTH),.ADDR_W(ADDR_W),.DATA_W(DATA_W)) impl(
   .clk(clk),.we_i(we_i),.waddr_i(waddr_i),.wdata_i(stored_w),
   .raddr_i(raddr_i),.rdata_o(stored_q));
 end
endmodule

module post_record_sdp_lut #(
    parameter integer DEPTH=300, ADDR_W=9, DATA_W=184
)(input wire clk,input wire we_i,input wire[ADDR_W-1:0]waddr_i,
  input wire[DATA_W-1:0]wdata_i,input wire[ADDR_W-1:0]raddr_i,
  output wire[DATA_W-1:0]rdata_o);
    (* syn_ramstyle="lut_ram" *) reg [DATA_W-1:0] mem[0:DEPTH-1];
    reg [DATA_W-1:0] ram_q,forward_data_r;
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
module post_record_sdp_block #(
    parameter integer DEPTH=300, ADDR_W=9, DATA_W=184
)(input wire clk,input wire we_i,input wire[ADDR_W-1:0]waddr_i,
  input wire[DATA_W-1:0]wdata_i,input wire[ADDR_W-1:0]raddr_i,
  output wire[DATA_W-1:0]rdata_o);
    (* syn_ramstyle="block_ram" *) reg [DATA_W-1:0] mem[0:DEPTH-1];
    reg [DATA_W-1:0] ram_q,forward_data_r;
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
    // Every accepted coordinate is clipped to0..640. Differences fit signed11.
    wire [9:0] ax1n=ax1[9:0],ay1n=ay1[9:0],ax2n=ax2[9:0],ay2n=ay2[9:0];
    wire [9:0] bx1n=bx1[9:0],by1n=by1[9:0],bx2n=bx2[9:0],by2n=by2[9:0];
    wire signed [10:0] aw_w=$signed({1'b0,ax2n})-$signed({1'b0,ax1n});
    wire signed [10:0] ah_w=$signed({1'b0,ay2n})-$signed({1'b0,ay1n});
    wire signed [10:0] bw_w=$signed({1'b0,bx2n})-$signed({1'b0,bx1n});
    wire signed [10:0] bh_w=$signed({1'b0,by2n})-$signed({1'b0,by1n});
    wire [9:0] ixhi=(ax2n<bx2n)?ax2n:bx2n, ixlo=(ax1n>bx1n)?ax1n:bx1n;
    wire [9:0] iyhi=(ay2n<by2n)?ay2n:by2n, iylo=(ay1n>by1n)?ay1n:by1n;
    wire signed [10:0] raw_iw_w=$signed({1'b0,ixhi})-$signed({1'b0,ixlo});
    wire signed [10:0] raw_ih_w=$signed({1'b0,iyhi})-$signed({1'b0,iylo});
    wire signed [10:0] clamp_iw_w=raw_iw_w[10]?11'sd0:raw_iw_w;
    wire signed [10:0] clamp_ih_w=raw_ih_w[10]?11'sd0:raw_ih_w;
    reg v1_r,v2_r;
    reg signed [10:0] aw_r,ah_r,bw_r,bh_r,iw1_r,ih1_r;
    reg signed [19:0] aa2_r,bb2_r,inter2_r;
    reg signed [10:0] iw2_r,ih2_r;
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
`ifndef SYNTHESIS
    always @(posedge clk)if(rst_n&&valid_i&&ready_o)begin
      if(ax1<0||ax1>640||ay1<0||ay1>640||ax2<0||ax2>640||ay2<0||ay2>640||
         bx1<0||bx1>640||by1<0||by1>640||bx2<0||bx2>640||by2<0||by2>640)
        $fatal(1,"NMS unclipped candidate reached prefix");
    end
`endif
endmodule
