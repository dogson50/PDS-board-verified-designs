// SPDX-License-Identifier: BSD-3-Clause
// Single-core, unified, non-inclusive L2 cache.
//
// The cache speaks in complete 32-byte lines on both sides.  The small
// line-level protocol deliberately has one outstanding transaction: this
// keeps the first integration deterministic and makes all AXI back-pressure
// visible at this boundary.  I-cache and D-cache adapters arbitrate before
// this block; DMA and MMIO bypass it.
//
// 64 KiB, two ways, 1024 sets, 32-byte lines.  Tags are physical-address
// tags.  Writes are write-back/write-allocate.  A full-line writeback miss
// can be installed without a memory read.  A failed writeback leaves its
// victim valid and dirty; a failed refill never installs the new tag.
`timescale 1ns/1ps

module l2_cache_core #(
    parameter integer SET_BITS    = 10,
    parameter integer OFFSET_BITS = 5,
    parameter integer TAG_BITS    = 32-SET_BITS-OFFSET_BITS
) (
    input  wire         clk_i,
    input  wire         rst_i,

    input  wire         req_valid_i,
    output wire         req_ready_o,
    input  wire         req_write_i,
    input  wire [31:0]  req_addr_i,
    input  wire [255:0] req_wdata_i,
    input  wire [31:0]  req_wstrb_i,

    output wire         rsp_valid_o,
    input  wire         rsp_ready_i,
    output wire [255:0] rsp_rdata_o,
    output wire         rsp_error_o,

    output wire         mem_req_valid_o,
    input  wire         mem_req_ready_i,
    output wire         mem_req_write_o,
    output wire [31:0]  mem_req_addr_o,
    output wire [255:0] mem_req_wdata_o,
    input  wire         mem_rsp_valid_i,
    output wire         mem_rsp_ready_o,
    input  wire [255:0] mem_rsp_rdata_i,
    input  wire         mem_rsp_error_i,

    input  wire         maint_valid_i,
    output wire         maint_ready_o,
    input  wire [1:0]   maint_cmd_i,
    input  wire [31:0]  maint_addr_i,
    output wire         maint_done_o,
    input  wire         maint_done_ready_i,
    output wire         maint_error_o,

    output wire         busy_o,
    output wire         hit_event_o,
    output wire         miss_event_o,
    output wire         writeback_event_o
);

    localparam integer SETS = (1 << SET_BITS);
    localparam [4:0] ST_INIT       = 5'd0,
                     ST_IDLE       = 5'd1,
                     ST_LOOKUP     = 5'd2,
                     ST_WB_REQ     = 5'd3,
                     ST_WB_WAIT    = 5'd4,
                     ST_REFILL_REQ = 5'd5,
                     ST_REFILL_WAIT= 5'd6,
                     ST_RESP       = 5'd7,
                     ST_M_SCAN     = 5'd8,
                     ST_M_LOOK     = 5'd9,
                     ST_M_WB_REQ   = 5'd10,
                     ST_M_WB_WAIT  = 5'd11,
                     ST_M_DONE     = 5'd12,
                     // Lookup is split into a RAM-read/compare cycle and a
                     // following decision/write cycle.  This prevents the
                     // tag RAM clock-to-out path from terminating directly
                     // at the data RAM write port.
                     ST_LOOKUP_DEC = 5'd13,
                     // Addressed maintenance gets a registered lookup
                     // result before it changes valid/dirty metadata.  This
                     // keeps tag-RAM compare delay off the metadata WE path.
                     ST_M_LOOK_DEC = 5'd14,
                     // Cache-array writes are committed through one
                     // registered write port after the producer state has
                     // captured the payload and continuation state.
                     ST_COMMIT     = 5'd15,
                     ST_WAY_SELECT = 5'd16,
                     ST_M_DATA_SELECT = 5'd17;

    reg [4:0] state_q;
    reg [SET_BITS-1:0] init_index_q;

    // Valid and dirty are kept with the physical tag.  The arrays have no
    // reset branch; ST_INIT invalidates every entry after reset.
    reg [TAG_BITS-1:0] tag0 [0:SETS-1];
    reg [TAG_BITS-1:0] tag1 [0:SETS-1];
    // These one-bit metadata arrays are intentionally kept in distributed
    // RAM.  Their BRAM clock-to-out delay was feeding the data-way address
    // mux; LUTRAM keeps the metadata local to the lookup logic while the
    // 256-bit data/tag arrays remain in DRM blocks.
    (* syn_ramstyle = "lut_ram" *) reg valid0 [0:SETS-1];
    (* syn_ramstyle = "lut_ram" *) reg valid1 [0:SETS-1];
    (* syn_ramstyle = "lut_ram" *) reg dirty0 [0:SETS-1];
    (* syn_ramstyle = "lut_ram" *) reg dirty1 [0:SETS-1];
    (* syn_ramstyle = "lut_ram" *) reg lru_q   [0:SETS-1]; // 0 selects way 0 next, 1 way 1
    reg [255:0] data0 [0:SETS-1];
    reg [255:0] data1 [0:SETS-1];

    reg req_write_q;
    reg [31:0] req_addr_q;
    reg [255:0] req_wdata_q;
    reg [31:0] req_wstrb_q;
    reg [SET_BITS-1:0] active_set_q;
    reg [TAG_BITS-1:0] req_tag_q;
    reg victim_way_q;
    reg victim_valid_q;
    reg victim_dirty_q;
    reg [TAG_BITS-1:0] victim_tag_q;
    reg [255:0] victim_data_q;
    reg [255:0] fill_buf_q;
    reg [255:0] response_q;
    reg response_error_q;
    reg miss_q;
    reg wb_context_maint_q;
    reg refill_skip_q;

    // Registered results of the tag/data lookup.  Keeping these values in
    // flip-flops gives the BRAM write port a full cycle of separation from
    // the tag compare and way-select fanout.
    // Local registered controls for eight 32-bit data groups.
    (* syn_preserve = 1, syn_keep = 1 *) reg [7:0] hit_way_bank_q;
    (* syn_preserve = 1, syn_keep = 1 *) reg [7:0] victim_way_bank_q;
    integer bank;
    reg lookup_hit_q;
    reg lookup_hit_way_q;
    reg lookup_choose_way_q;
    reg lookup_chosen_valid_q;
    reg lookup_chosen_dirty_q;
    reg [TAG_BITS-1:0] lookup_chosen_tag_q;
    reg [255:0] lookup_chosen_data_q;

    reg wr_pending_q;
    reg wr_way_q;
    reg [SET_BITS-1:0] wr_set_q;
    reg [TAG_BITS-1:0] wr_tag_q;
    reg [255:0] wr_data_q;
    reg wr_data_en_q, wr_tag_en_q, wr_valid_en_q, wr_dirty_en_q;
    reg wr_valid_val_q;
    (* syn_useenables=0 *) reg wr_dirty_val_q;
    reg wr_lru_en_q, wr_lru_val_q;
    reg [1:0] commit_route_q /* synthesis syn_useenables = 0 */;

    reg [1:0] maint_cmd_q;
    reg [31:0] maint_addr_q;
    reg [TAG_BITS-1:0] maint_tag_q;
    reg maint_way_q;
    reg maint_lookup_hit_q;
    reg maint_lookup_dirty_q;
    reg maint_lookup_way_q;
    reg [TAG_BITS-1:0] maint_wb_tag_q;
    reg [255:0] maint_wb_data_q;
    reg maint_error_q;
    reg maint_wb_had_q;

    wire [SET_BITS-1:0] req_set_w = req_addr_q[OFFSET_BITS+SET_BITS-1:OFFSET_BITS];
    wire [TAG_BITS-1:0] req_tag_w = req_addr_q[31:OFFSET_BITS+SET_BITS];
    function [255:0] merge_bytes;
        input [255:0] old_line;
        input [255:0] new_line;
        input [31:0]  strobes;
        integer k;
        begin
            merge_bytes = old_line;
            for (k = 0; k < 32; k = k + 1)
                if (strobes[k]) merge_bytes[k*8 +: 8] = new_line[k*8 +: 8];
        end
    endfunction

    // Single physical read per way, prepared on existing lookup/commit edges.
    // Only a qualified ST_COMMIT observes this payload. Prepare it in the
    // original producer states without the late RAM-hit/handshake enables.
    always @(posedge clk_i) begin
        if (rst_i) wr_dirty_val_q<=1'b0;
        else case (state_q)
            ST_LOOKUP_DEC,ST_WB_WAIT: wr_dirty_val_q<=1'b1;
            ST_REFILL_WAIT: wr_dirty_val_q<=req_write_q;
            ST_M_SCAN,ST_M_LOOK_DEC,ST_M_WB_WAIT: wr_dirty_val_q<=1'b0;
            default: begin end
        endcase
    end
    // ST_COMMIT consumes the preceding producer edge only. Its continuation
    // payload need not wait for the metadata-hit or memory-response enables.
    always @(posedge clk_i) begin
        if (rst_i) commit_route_q <= 2'd0;
        else case (state_q)
            ST_LOOKUP_DEC,ST_WB_WAIT,ST_REFILL_WAIT: commit_route_q <= 2'd0;
            ST_M_SCAN: commit_route_q <= (maint_way_q && (&active_set_q)) ? 2'd2 : 2'd1;
            ST_M_LOOK_DEC: commit_route_q <= 2'd2;
            ST_M_WB_WAIT: commit_route_q <=
                ((maint_cmd_q==0 || maint_cmd_q==1) && !(maint_way_q && (&active_set_q))) ? 2'd1 : 2'd2;
            default: begin end
        endcase
    end
    // Requests and maintenance are mutually exclusive until completion.
    // Their common live set remains stable through the original commit.
    wire[SET_BITS-1:0]common_read_set=
        state_q==ST_IDLE&&maint_valid_i&&maint_ready_o ?
            (((maint_cmd_i==0)||(maint_cmd_i==1))?{SET_BITS{1'b0}}:maint_addr_i[OFFSET_BITS+SET_BITS-1:OFFSET_BITS]):
        state_q==ST_IDLE&&req_valid_i&&req_ready_o ? req_addr_i[OFFSET_BITS+SET_BITS-1:OFFSET_BITS]:
        active_set_q;
    reg[255:0]data0_read_q;
    always@(posedge clk_i)if(1'b1)data0_read_q<=data0[common_read_set];
    reg[255:0]data1_read_q;
    always@(posedge clk_i)if(1'b1)data1_read_q<=data1[common_read_set];
    reg[TAG_BITS-1:0]tag0_read_q;
    always@(posedge clk_i)if(1'b1)tag0_read_q<=tag0[common_read_set];
    reg[TAG_BITS-1:0]tag1_read_q;
    always@(posedge clk_i)if(1'b1)tag1_read_q<=tag1[common_read_set];
    wire[SET_BITS-1:0]array_read_set=active_set_q;
    wire hit0_w = valid0[array_read_set] && (tag0_read_q == req_tag_q);
    wire hit1_w = valid1[array_read_set] && (tag1_read_q == req_tag_q);
    wire any_hit_w = hit0_w || hit1_w;
    wire hit_way_w = hit1_w && !hit0_w;
    wire choose_way_w = !valid0[array_read_set] ? 1'b0 :
                        !valid1[array_read_set] ? 1'b1 : lru_q[array_read_set];
    wire chosen_dirty_w = choose_way_w ? dirty1[array_read_set] : dirty0[array_read_set];
    wire chosen_valid_w = choose_way_w ? valid1[array_read_set] : valid0[array_read_set];
    wire [TAG_BITS-1:0] chosen_tag_w = choose_way_w ? tag1_read_q : tag0_read_q;
    wire [255:0] chosen_data_w = choose_way_w ? data1_read_q : data0_read_q;
    wire [31:0] chosen_addr_w = {chosen_tag_w, active_set_q, {OFFSET_BITS{1'b0}}};

    // Address of a selected maintenance line.  For a full sweep these wires
    // are ignored and the current scan entry is selected in ST_M_LOOK.
    wire m_hit0_w = valid0[array_read_set] && (tag0_read_q == maint_tag_q);
    wire m_hit1_w = valid1[array_read_set] && (tag1_read_q == maint_tag_q);
    wire m_choose_way_w = m_hit0_w ? 1'b0 : 1'b1;
    wire maint_full_w = (maint_cmd_q == 2'd0) || (maint_cmd_q == 2'd1);
    // Full sweeps already select a way with maint_way_q.  Addressed line
    // maintenance selects the matching way from its tag comparison.
    wire m_active_way_w = maint_full_w ? maint_way_q : m_choose_way_w;
    wire [TAG_BITS-1:0] m_tag_w = m_active_way_w ? tag1_read_q : tag0_read_q;
    wire [255:0] m_data_w = m_active_way_w ? data1_read_q : data0_read_q;
    wire [31:0] m_line_addr_w = {m_tag_w, active_set_q, {OFFSET_BITS{1'b0}}};

    // Maintenance has explicit priority when both producers present a token;
    // this avoids a valid/ready deadlock at the integration boundary.
    assign req_ready_o = (state_q == ST_IDLE) && !maint_valid_i;
    assign maint_ready_o = (state_q == ST_IDLE);
    assign busy_o = (state_q != ST_IDLE);
    assign rsp_valid_o = (state_q == ST_RESP);
    assign rsp_rdata_o = response_q;
    assign rsp_error_o = response_error_q;
    assign maint_done_o = (state_q == ST_M_DONE);
    assign maint_error_o = maint_error_q;

    assign mem_req_valid_o = (state_q == ST_WB_REQ) || (state_q == ST_REFILL_REQ) ||
                             (state_q == ST_M_WB_REQ);
    assign mem_req_write_o = (state_q == ST_WB_REQ) || (state_q == ST_M_WB_REQ);
    assign mem_req_addr_o = (state_q == ST_WB_REQ) ? {victim_tag_q, active_set_q, {OFFSET_BITS{1'b0}}} :
                            (state_q == ST_M_WB_REQ) ?
                                {maint_wb_tag_q, active_set_q, {OFFSET_BITS{1'b0}}} :
                            {req_addr_q[31:OFFSET_BITS], {OFFSET_BITS{1'b0}}};
    assign mem_req_wdata_o = (state_q == ST_WB_REQ) ? victim_data_q :
                             (state_q == ST_M_WB_REQ) ? maint_wb_data_q :
                             fill_buf_q;
    assign mem_rsp_ready_o = (state_q == ST_WB_WAIT) || (state_q == ST_REFILL_WAIT) ||
                             (state_q == ST_M_WB_WAIT);
    assign hit_event_o = (state_q == ST_LOOKUP) && any_hit_w;
    assign miss_event_o = (state_q == ST_LOOKUP) && !any_hit_w;
    assign writeback_event_o = (state_q == ST_WB_REQ) || (state_q == ST_M_WB_REQ);

    always @(posedge clk_i) begin
        if (rst_i) begin
            state_q <= ST_INIT;
            init_index_q <= {SET_BITS{1'b0}};
            req_write_q <= 1'b0;
            req_addr_q <= 32'b0;
            req_wdata_q <= 256'b0;
            req_wstrb_q <= 32'b0;
            req_tag_q <= {TAG_BITS{1'b0}};
            victim_way_q <= 1'b0;
            victim_valid_q <= 1'b0;
            victim_dirty_q <= 1'b0;
            victim_tag_q <= {TAG_BITS{1'b0}};
            victim_data_q <= 256'b0;
            fill_buf_q <= 256'b0;
            response_q <= 256'b0;
            response_error_q <= 1'b0;
            miss_q <= 1'b0;
            wb_context_maint_q <= 1'b0;
            refill_skip_q <= 1'b0;
            hit_way_bank_q <= 8'b0;
            victim_way_bank_q <= 8'b0;
            lookup_hit_q <= 1'b0;
            lookup_hit_way_q <= 1'b0;
            lookup_choose_way_q <= 1'b0;
            lookup_chosen_valid_q <= 1'b0;
            lookup_chosen_dirty_q <= 1'b0;
            lookup_chosen_tag_q <= {TAG_BITS{1'b0}};
            lookup_chosen_data_q <= 256'b0;
            wr_pending_q <= 1'b0;
            wr_way_q <= 1'b0;
            wr_set_q <= {SET_BITS{1'b0}};
            wr_tag_q <= {TAG_BITS{1'b0}};
            wr_data_q <= 256'b0;
            wr_data_en_q <= 1'b0;
            wr_tag_en_q <= 1'b0;
            wr_valid_en_q <= 1'b0;
            wr_dirty_en_q <= 1'b0;
            wr_valid_val_q <= 1'b0;

            wr_lru_en_q <= 1'b0;
            wr_lru_val_q <= 1'b0;
            ;
            maint_cmd_q <= 2'b0;
            maint_addr_q <= 32'b0;
            active_set_q <= {SET_BITS{1'b0}};
            maint_tag_q <= {TAG_BITS{1'b0}};
            maint_way_q <= 1'b0;
            maint_lookup_hit_q <= 1'b0;
            maint_lookup_dirty_q <= 1'b0;
            maint_lookup_way_q <= 1'b0;
            maint_wb_tag_q <= {TAG_BITS{1'b0}};
            maint_wb_data_q <= 256'b0;
            maint_error_q <= 1'b0;
            maint_wb_had_q <= 1'b0;
        end else begin
            case (state_q)
                ST_INIT: begin
                    valid0[init_index_q] <= 1'b0;
                    valid1[init_index_q] <= 1'b0;
                    dirty0[init_index_q] <= 1'b0;
                    dirty1[init_index_q] <= 1'b0;
                    lru_q[init_index_q] <= 1'b0;
                    if (&init_index_q) begin
                        init_index_q <= 0;
                        state_q <= ST_IDLE;
                    end else init_index_q <= init_index_q + 1'b1;
                end

                ST_IDLE: begin
                    if (maint_valid_i && maint_ready_o) begin
                        maint_cmd_q <= maint_cmd_i;
                        maint_addr_q <= maint_addr_i;
                        active_set_q <= maint_addr_i[OFFSET_BITS+SET_BITS-1:OFFSET_BITS];
                        maint_tag_q <= maint_addr_i[31:OFFSET_BITS+SET_BITS];
                        maint_error_q <= 1'b0;
                        maint_wb_had_q <= 1'b0;
                        // cmd 0/1 sweep all sets and ways; cmd 2/3 address one line.
                        if ((maint_cmd_i == 2'd0) || (maint_cmd_i == 2'd1)) begin
                            active_set_q <= 0;
                            maint_way_q <= 0;
                        end
                        state_q <= ((maint_cmd_i == 2'd0) || (maint_cmd_i == 2'd1)) ?
                                   ST_M_SCAN : ST_M_LOOK;
                    end else if (req_valid_i && req_ready_o) begin
                        req_write_q <= req_write_i;
                        req_addr_q <= req_addr_i;
                        req_wdata_q <= req_wdata_i;
                        req_wstrb_q <= req_wstrb_i;
                        active_set_q <= req_addr_i[OFFSET_BITS+SET_BITS-1:OFFSET_BITS];
                        req_tag_q <= req_addr_i[31:OFFSET_BITS+SET_BITS];
                        response_error_q <= 1'b0;
                        miss_q <= 1'b0;
                        state_q <= ST_LOOKUP;
                    end
                end

                ST_LOOKUP: begin
                    // Capture all RAM-dependent lookup results first.  The
                    // following state consumes only registered values.
                    lookup_hit_q <= any_hit_w;
                    lookup_hit_way_q <= hit_way_w;
                    lookup_choose_way_q <= choose_way_w;
                    lookup_chosen_valid_q <= chosen_valid_w;
                    lookup_chosen_dirty_q <= chosen_dirty_w;
                    lookup_chosen_tag_q <= chosen_tag_w;
                    hit_way_bank_q <= {8{hit_way_w}};
                    // Hit and miss consume only their respective selected line.
                    victim_way_bank_q <= {8{any_hit_w ? hit_way_w : choose_way_w}};
                    state_q <= ST_WAY_SELECT;
                end

                ST_WAY_SELECT: begin
                    // RAM address remains stable. Only registered way controls
                    // drive data selection; tag comparison ends one cycle earlier.
                    for (bank = 0; bank < 8; bank = bank + 1) begin
                        lookup_chosen_data_q[bank*32 +: 32] <= victim_way_bank_q[bank] ?
                            data1_read_q[bank*32 +: 32] : data0_read_q[bank*32 +: 32];
                    end
                    state_q <= ST_LOOKUP_DEC;
                end

                ST_LOOKUP_DEC: begin
                    if (lookup_hit_q) begin
                        // A hit never needs the memory side.  Merge byte
                        // writes from the registered line and return it.
                        response_q <= req_write_q ?
                            merge_bytes(lookup_chosen_data_q,
                                        req_wdata_q, req_wstrb_q) :
                            lookup_chosen_data_q;
                        wr_pending_q <= 1'b1;
                        wr_way_q <= lookup_hit_way_q;
                        wr_set_q <= active_set_q;
                        wr_data_q <= req_write_q ?
                            merge_bytes(lookup_chosen_data_q, req_wdata_q, req_wstrb_q) :
                            lookup_chosen_data_q;
                        wr_tag_q <= req_tag_q;
                        wr_data_en_q <= req_write_q;
                        wr_tag_en_q <= 1'b0;
                        wr_valid_en_q <= 1'b0;
                        wr_dirty_en_q <= req_write_q;
                        wr_valid_val_q <= 1'b0;

                        wr_lru_en_q <= 1'b1;
                        wr_lru_val_q <= lookup_hit_way_q ? 1'b0 : 1'b1;
                        ;
                        if (req_write_q) begin
                            // Array updates are applied in ST_COMMIT.
                        end
                        state_q <= ST_COMMIT;
                    end else begin
                        miss_q <= 1'b1;
                        victim_way_q <= lookup_choose_way_q;
                        victim_valid_q <= lookup_chosen_valid_q;
                        victim_dirty_q <= lookup_chosen_dirty_q;
                        victim_tag_q <= lookup_chosen_tag_q;
                        victim_data_q <= lookup_chosen_data_q;
                        // Full-line stores provide all bytes and can install
                        // without a read-for-ownership transaction.
                        refill_skip_q <= req_write_q && (&req_wstrb_q);
                        if (lookup_chosen_valid_q && lookup_chosen_dirty_q) begin
                            state_q <= ST_WB_REQ;
                            wb_context_maint_q <= 1'b0;
                        end else if (req_write_q && (&req_wstrb_q)) begin
                            fill_buf_q <= req_wdata_q;
                            state_q <= ST_RESP;
                            response_q <= req_wdata_q;
                            wr_pending_q <= 1'b1;
                            wr_way_q <= lookup_choose_way_q;
                            wr_set_q <= active_set_q;
                            wr_tag_q <= req_tag_q;
                            wr_data_q <= req_wdata_q;
                            wr_data_en_q <= 1'b1;
                            wr_tag_en_q <= 1'b1;
                            wr_valid_en_q <= 1'b1;
                            wr_dirty_en_q <= 1'b1;
                            wr_valid_val_q <= 1'b1;

                            wr_lru_en_q <= 1'b1;
                            wr_lru_val_q <= ~lookup_choose_way_q;
                            ;
                            state_q <= ST_COMMIT;
                        end else begin
                            state_q <= ST_REFILL_REQ;
                            wb_context_maint_q <= 1'b0;
                        end
                    end
                end

                ST_WB_REQ: begin
                    if (mem_req_ready_i) state_q <= ST_WB_WAIT;
                end
                ST_WB_WAIT: begin
                    if (mem_rsp_valid_i && mem_rsp_ready_o) begin
                        if (mem_rsp_error_i) begin
                            // Leave the old line untouched, including dirty.
                            response_error_q <= 1'b1;
                            response_q <= 256'b0;
                            state_q <= ST_RESP;
                        end else begin
                            // Keep old metadata until a successful refill.  The
                            // writeback is now durable, but retaining dirty on a
                            // subsequent refill error is safe and retryable.
                            if (wb_context_maint_q) state_q <= ST_M_LOOK;
                            else state_q <= refill_skip_q ? ST_RESP : ST_REFILL_REQ;
                            if (refill_skip_q) begin
                                response_q <= req_wdata_q;
                                wr_pending_q <= 1'b1;
                                wr_way_q <= victim_way_q;
                                wr_set_q <= active_set_q;
                                wr_tag_q <= req_tag_q;
                                wr_data_q <= req_wdata_q;
                                wr_data_en_q <= 1'b1;
                                wr_tag_en_q <= 1'b1;
                                wr_valid_en_q <= 1'b1;
                                wr_dirty_en_q <= 1'b1;
                                wr_valid_val_q <= 1'b1;

                                wr_lru_en_q <= 1'b1;
                                wr_lru_val_q <= ~victim_way_q;
                                ;
                                state_q <= ST_COMMIT;
                            end
                        end
                    end
                end

                ST_REFILL_REQ: begin
                    if (mem_req_ready_i) state_q <= ST_REFILL_WAIT;
                end
                ST_REFILL_WAIT: begin
                    if (mem_rsp_valid_i && mem_rsp_ready_o) begin
                        if (mem_rsp_error_i) begin
                            response_error_q <= 1'b1;
                            response_q <= 256'b0;
                            // No valid/tag/data write occurs on an error.
                            state_q <= ST_RESP;
                        end else begin
                            fill_buf_q <= mem_rsp_rdata_i;
                            response_q <= req_write_q ?
                                merge_bytes(mem_rsp_rdata_i, req_wdata_q, req_wstrb_q) : mem_rsp_rdata_i;
                            wr_pending_q <= 1'b1;
                            wr_way_q <= victim_way_q;
                            wr_set_q <= active_set_q;
                            wr_tag_q <= req_tag_q;
                            wr_data_q <= req_write_q ? merge_bytes(mem_rsp_rdata_i, req_wdata_q, req_wstrb_q) : mem_rsp_rdata_i;
                            wr_data_en_q <= 1'b1;
                            wr_tag_en_q <= 1'b1;
                            wr_valid_en_q <= 1'b1;
                            wr_dirty_en_q <= 1'b1;
                            wr_valid_val_q <= 1'b1;

                            wr_lru_en_q <= 1'b1;
                            wr_lru_val_q <= ~victim_way_q;
                            ;
                            state_q <= ST_COMMIT;
                        end
                    end
                end

                ST_RESP: begin
                    if (rsp_ready_i) state_q <= ST_IDLE;
                end

                ST_COMMIT: begin
                    // Single registered commit point for all cache-array
                    // writes.  The producer state has already selected the
                    // way/set and the continuation state, so array address
                    // and WE no longer depend directly on the FSM decode.
                    if (wr_pending_q) begin
                        if (wr_data_en_q) begin
                            if (wr_way_q) data1[wr_set_q] <= wr_data_q;
                            else data0[wr_set_q] <= wr_data_q;
                        end
                        if (wr_tag_en_q) begin
                            if (wr_way_q) tag1[wr_set_q] <= wr_tag_q;
                            else tag0[wr_set_q] <= wr_tag_q;
                        end
                        if (wr_valid_en_q) begin
                            if (wr_way_q) valid1[wr_set_q] <= wr_valid_val_q;
                            else valid0[wr_set_q] <= wr_valid_val_q;
                        end
                        if (wr_dirty_en_q) begin
                            if (wr_way_q) dirty1[wr_set_q] <= wr_dirty_val_q;
                            else dirty0[wr_set_q] <= wr_dirty_val_q;
                        end
                        if (wr_lru_en_q) lru_q[wr_set_q] <= wr_lru_val_q;
                        wr_pending_q <= 1'b0;
                        state_q <= commit_route_q==2'd1 ? ST_M_SCAN : commit_route_q==2'd2 ? ST_M_DONE : ST_RESP;
                    end else state_q <= ST_IDLE;
                end

                // A maintenance sweep visits both ways of every set.  Dirty
                // lines are written back before either cleaning or invalidation.
                ST_M_SCAN: begin
                    // Only a dirty scan exposes this payload on the memory port.
                    maint_wb_tag_q <= maint_way_q ? tag1_read_q : tag0_read_q;
                    maint_wb_data_q <= maint_way_q ? data1_read_q : data0_read_q;
                    if ((maint_way_q == 1'b0 && valid0[array_read_set] && dirty0[array_read_set]) ||
                        (maint_way_q == 1'b1 && valid1[array_read_set] && dirty1[array_read_set])) begin
                        state_q <= ST_M_WB_REQ;
                    end else begin
                        wr_pending_q <= 1'b1;
                        wr_way_q <= maint_way_q;
                        wr_set_q <= active_set_q;
                        wr_data_en_q <= 1'b0;
                        wr_tag_en_q <= 1'b0;
                        wr_valid_en_q <= (maint_cmd_q == 2'd1);
                        wr_dirty_en_q <= 1'b1;
                        wr_valid_val_q <= 1'b0;

                        if (maint_way_q == 0) maint_way_q <= 1'b1;
                        else if (&active_set_q) begin ; state_q <= ST_COMMIT; end
                        else begin
                            active_set_q <= active_set_q + 1'b1;
                            maint_way_q <= 1'b0;
                            ;
                            state_q <= ST_COMMIT;
                        end
                        if (maint_way_q == 0) begin ; state_q <= ST_COMMIT; end
                    end
                end
                ST_M_LOOK: begin
                    // Capture the addressed-line lookup.  The following
                    // state consumes only these registers, so tag compares
                    // cannot feed valid/dirty write enables in one cycle.
                    maint_lookup_hit_q <= m_hit0_w || m_hit1_w;
                    maint_lookup_way_q <= m_choose_way_w;
                    maint_lookup_dirty_q <= m_choose_way_w ? dirty1[array_read_set] : dirty0[array_read_set];
                    state_q <= ST_M_DATA_SELECT;
                end
                ST_M_DATA_SELECT: begin
                    maint_wb_tag_q <= maint_lookup_way_q ? tag1_read_q : tag0_read_q;
                    maint_wb_data_q <= maint_lookup_way_q ? data1_read_q : data0_read_q;
                    state_q <= ST_M_LOOK_DEC;
                end
                ST_M_LOOK_DEC: begin
                    // Line maintenance completes on a miss.  On a hit, save
                    // the selected way and use the same writeback handshake.
                    if (!maint_lookup_hit_q) state_q <= ST_M_DONE;
                    else begin
                        maint_way_q <= maint_lookup_way_q;
                        if (maint_lookup_dirty_q) begin
                            state_q <= ST_M_WB_REQ;
                        end else begin
                            wr_pending_q <= 1'b1;
                            wr_way_q <= maint_lookup_way_q;
                            wr_set_q <= active_set_q;
                            wr_data_en_q <= 1'b0;
                            wr_tag_en_q <= 1'b0;
                            wr_valid_en_q <= (maint_cmd_q == 2'd3);
                            wr_dirty_en_q <= (maint_cmd_q == 2'd2) || (maint_cmd_q == 2'd3);
                            wr_valid_val_q <= 1'b0;

                            ;
                            if (maint_cmd_q == 2'd2 || maint_cmd_q == 2'd3) begin
                                // Metadata update is committed in ST_COMMIT.
                            end
                            if (maint_cmd_q == 2'd3) begin
                                // Metadata update is committed in ST_COMMIT.
                            end
                            state_q <= ST_COMMIT;
                        end
                    end
                end
                ST_M_WB_REQ: begin
                    if (mem_req_ready_i) state_q <= ST_M_WB_WAIT;
                end
                ST_M_WB_WAIT: begin
                    if (mem_rsp_valid_i && mem_rsp_ready_o) begin
                        if (mem_rsp_error_i) begin
                            maint_error_q <= 1'b1;
                            state_q <= ST_M_DONE;
                        end else begin
                            wr_pending_q <= 1'b1;
                            wr_way_q <= maint_way_q;
                            wr_set_q <= active_set_q;
                            wr_data_en_q <= 1'b0;
                            wr_tag_en_q <= 1'b0;
                            wr_valid_en_q <= (maint_cmd_q == 2'd1) || (maint_cmd_q == 2'd3);
                            wr_dirty_en_q <= 1'b1;
                            wr_valid_val_q <= 1'b0;

                            if (maint_cmd_q == 2'd0 || maint_cmd_q == 2'd1) begin
                                if (maint_way_q == 0) begin
                                    maint_way_q <= 1'b1;
                                    ;
                                end else if (&active_set_q) begin
                                    ;
                                end else begin
                                    active_set_q <= active_set_q + 1'b1;
                                    maint_way_q <= 1'b0;
                                    ;
                                end
                            end else ;
                            state_q <= ST_COMMIT;
                        end
                    end
                end
                ST_M_DONE: begin
                    if (maint_done_ready_i) state_q <= ST_IDLE;
                end
                default: state_q <= ST_INIT;
            endcase
        end
    end

`ifndef SYNTHESIS
    always @(posedge clk_i) begin
        if (!rst_i) begin
            if (rsp_valid_o && !rsp_ready_i && state_q != ST_RESP)
                $fatal(1, "L2 response protocol changed while stalled");
            if (mem_req_valid_o && !mem_req_ready_i &&
                ((state_q != ST_WB_REQ) && (state_q != ST_REFILL_REQ) && (state_q != ST_M_WB_REQ)))
                $fatal(1, "L2 memory request protocol changed while stalled");
        end
    end
`endif
endmodule
