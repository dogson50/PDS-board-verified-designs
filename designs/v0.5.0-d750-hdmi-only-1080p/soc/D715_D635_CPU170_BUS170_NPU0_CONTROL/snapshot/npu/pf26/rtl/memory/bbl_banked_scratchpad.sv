`timescale 1ns/1ps
module bbl_banked_scratchpad #(
    parameter integer BANKS = 8,
    parameter integer DEPTH = 256,
    parameter integer BANK_W = (BANKS <= 2) ? 1 : $clog2(BANKS),
    parameter integer ADDR_W = (DEPTH <= 2) ? 1 : $clog2(DEPTH)
) (
    input  wire                 clk,
    input  wire                 rst_n,

    input  wire                 host_valid_i,
    output wire                 host_ready_o,
    input  wire                 host_write_i,
    input  wire [BANK_W-1:0]    host_bank_i,
    input  wire [ADDR_W-1:0]    host_row_i,
    input  wire                 host_half_i,
    input  wire [63:0]          host_wdata_i,
    input  wire [7:0]           host_wstrb_i,
    output reg                  host_rvalid_o,
    output reg  [63:0]          host_rdata_o,

    input  wire                 rd0_valid_i,
    output wire                 rd0_ready_o,
    input  wire [BANK_W-1:0]    rd0_bank_i,
    input  wire [ADDR_W-1:0]    rd0_row_i,
    output reg                  rd0_rsp_valid_o,
    output reg  [127:0]         rd0_rsp_data_o,

    input  wire                 rd1_valid_i,
    output wire                 rd1_ready_o,
    input  wire [BANK_W-1:0]    rd1_bank_i,
    input  wire [ADDR_W-1:0]    rd1_row_i,
    output reg                  rd1_rsp_valid_o,
    output reg  [127:0]         rd1_rsp_data_o,

    input  wire                 wr_valid_i,
    output wire                 wr_ready_o,
    input  wire [BANK_W-1:0]    wr_bank_i,
    input  wire [ADDR_W-1:0]    wr_row_i,
    input  wire [127:0]         wr_data_i,
    input  wire [15:0]          wr_strb_i
);
    wire [BANKS-1:0] bank_host_rvalid_w;
    wire [63:0] bank_host_rdata_w [0:BANKS-1];
    wire [BANKS-1:0] bank_local_rvalid_w;
    wire [127:0] bank_local_rdata_w [0:BANKS-1];
    wire [BANKS-1:0] bank_host_ready_w;
    wire [BANKS-1:0] bank_local_rd_ready_w;
    wire [BANKS-1:0] bank_local_wr_ready_w;

    // The BRAMs already provide synchronous outputs, but selecting one of the
    // physical banks used to leave an 8:1 mux directly on the BRAM-to-DSP
    // timing path.  Keep the request-bank tag for the mux stage, then register
    // the selected 128-bit operand before it leaves the scratchpad.  The two
    // stages remain fully pipelined: latency grows by one cycle, bandwidth is
    // still one A/B row pair per cycle.
    // First stage: turn each incoming bank number into a registered one-hot
    // bank-local request.  The bank decoder and rd0/rd1 row selection therefore
    // end at nearby FFs instead of at BRAM address pins.
    reg              rd0_req_valid_r;
    reg              rd1_req_valid_r;
    reg [BANK_W-1:0] rd0_req_bank_r;
    reg [BANK_W-1:0] rd1_req_bank_r;
    reg [BANKS-1:0]  rd0_req_bank_oh_r;
    reg [BANKS-1:0]  rd1_req_bank_oh_r;
    reg [ADDR_W-1:0] rd0_req_row_r;
    reg [ADDR_W-1:0] rd1_req_row_r;

    // Second/third stages: select the synchronous BRAM response and register
    // the 128-bit operand at the scratchpad/compute boundary.
    reg [BANK_W-1:0] rd0_rsp_bank_r;
    reg [BANK_W-1:0] rd1_rsp_bank_r;
    reg              rd0_select_valid_r;
    reg              rd1_select_valid_r;

    // R2c local-write boundary.  GEMM/Post may still present one 128-bit row
    // every cycle, but their address/data/control now terminate in nearby FFs
    // before bank decode and BRAM write-enable generation.
    reg              wr_req_valid_r;
    reg [BANK_W-1:0] wr_req_bank_r;
    reg [BANKS-1:0]  wr_req_bank_oh_r;
    reg [ADDR_W-1:0] wr_req_row_r;
    reg [127:0]      wr_req_data_r;
    reg [15:0]       wr_req_strb_r;

    reg [63:0]       host_selected_data_w;
    reg [127:0]      rd0_selected_data_w;
    reg [127:0]      rd1_selected_data_w;

    wire rd_pair_active_w = rd0_valid_i && rd1_valid_i;
    wire rd_pair_conflict_w = rd_pair_active_w && (rd0_bank_i == rd1_bank_i);

    // BRAM port A accepts either the DMA host or the registered local write;
    // port B independently accepts one local read.  Therefore local read/write
    // traffic to the same bank no longer conflicts.  Two local reads to the
    // same bank still share port B and remain an atomic conflict.
    assign host_ready_o = rst_n && bank_host_ready_w[host_bank_i];
    assign wr_ready_o  = rst_n;
    assign rd0_ready_o = rst_n && !rd_pair_conflict_w;
    assign rd1_ready_o = rst_n;

    wire rd0_fire_w = rd0_valid_i && rd0_ready_o;
    wire rd1_fire_w = rd1_valid_i && rd1_ready_o;
    wire wr_fire_w  = wr_valid_i  && wr_ready_o;

    integer m;
    always @* begin
        host_selected_data_w = 64'b0;
        rd0_selected_data_w = 128'b0;
        rd1_selected_data_w = 128'b0;
        for (m=0; m<BANKS; m=m+1) begin
            if (bank_host_rvalid_w[m]) host_selected_data_w = bank_host_rdata_w[m];
            if (rd0_rsp_bank_r == m[BANK_W-1:0])
                rd0_selected_data_w = bank_local_rdata_w[m];
            if (rd1_rsp_bank_r == m[BANK_W-1:0])
                rd1_selected_data_w = bank_local_rdata_w[m];
        end
    end

    // Registered bank-selected operand response.  On a continuous request
    // stream, the mux selects request N while the output register presents
    // request N-1, so no read-bandwidth bubble is introduced.
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            host_rvalid_o <= 1'b0;
            host_rdata_o <= 64'b0;
            rd0_req_valid_r <= 1'b0;
            rd1_req_valid_r <= 1'b0;
            rd0_req_bank_r <= {BANK_W{1'b0}};
            rd1_req_bank_r <= {BANK_W{1'b0}};
            rd0_req_bank_oh_r <= {BANKS{1'b0}};
            rd1_req_bank_oh_r <= {BANKS{1'b0}};
            rd0_req_row_r <= {ADDR_W{1'b0}};
            rd1_req_row_r <= {ADDR_W{1'b0}};
            rd0_select_valid_r <= 1'b0;
            rd1_select_valid_r <= 1'b0;
            rd0_rsp_valid_o <= 1'b0;
            rd1_rsp_valid_o <= 1'b0;
            rd0_rsp_data_o <= 128'b0;
            rd1_rsp_data_o <= 128'b0;
            rd0_rsp_bank_r <= {BANK_W{1'b0}};
            rd1_rsp_bank_r <= {BANK_W{1'b0}};
            wr_req_valid_r <= 1'b0;
            wr_req_bank_r <= {BANK_W{1'b0}};
            wr_req_bank_oh_r <= {BANKS{1'b0}};
            wr_req_row_r <= {ADDR_W{1'b0}};
            wr_req_data_r <= 128'b0;
            wr_req_strb_r <= 16'b0;
        end else begin
            // Register the selected 64-bit host response at the scratchpad
            // boundary.  This removes the BRAM-to-Store-LUTRAM path while
            // preserving one response per cycle after the added latency.
            host_rvalid_o <= |bank_host_rvalid_w;
            if (|bank_host_rvalid_w) host_rdata_o <= host_selected_data_w;

            // Input request stage.  It is consumed by the BRAM port every
            // cycle, so valid can be replaced directly without a throughput
            // bubble.
            rd0_req_valid_r <= rd0_fire_w;
            rd1_req_valid_r <= rd1_fire_w;
            // S112: payload is sampled every cycle; registered valid alone says
            // whether the sample is a transaction.  Invalid-cycle overwrites
            // are therefore harmless and the long fire/ready predicate no
            // longer fans out to bank/onehot/row clock-enable pins.
            rd0_req_bank_r <= rd0_bank_i;
            rd0_req_bank_oh_r <= ({{(BANKS-1){1'b0}},1'b1} << rd0_bank_i);
            rd0_req_row_r <= rd0_row_i;
            rd1_req_bank_r <= rd1_bank_i;
            rd1_req_bank_oh_r <= ({{(BANKS-1){1'b0}},1'b1} << rd1_bank_i);
            rd1_req_row_r <= rd1_row_i;

            // Fully pipelined write capture: request N is committed by the
            // bank port while request N+1 is captured here.
            wr_req_valid_r <= wr_fire_w;
            if (wr_fire_w) begin
                wr_req_bank_r <= wr_bank_i;
                wr_req_bank_oh_r <= ({{(BANKS-1){1'b0}},1'b1} << wr_bank_i);
                wr_req_row_r <= wr_row_i;
                wr_req_data_r <= wr_data_i;
                wr_req_strb_r <= wr_strb_i;
            end

            rd0_rsp_valid_o <= rd0_select_valid_r;
            rd1_rsp_valid_o <= rd1_select_valid_r;
            if (rd0_select_valid_r) rd0_rsp_data_o <= rd0_selected_data_w;
            if (rd1_select_valid_r) rd1_rsp_data_o <= rd1_selected_data_w;
            rd0_select_valid_r <= rd0_req_valid_r;
            rd1_select_valid_r <= rd1_req_valid_r;
            if (rd0_req_valid_r) rd0_rsp_bank_r <= rd0_req_bank_r;
            if (rd1_req_valid_r) rd1_rsp_bank_r <= rd1_req_bank_r;
        end
    end

    generate
        genvar g;
        for (g=0; g<BANKS; g=g+1) begin : G_BANK
            wire host_sel_w = host_valid_i && (host_bank_i == g[BANK_W-1:0]);
            wire local_wr_sel_w = wr_req_valid_r && wr_req_bank_oh_r[g];
            wire local_rd0_sel_w = rd0_req_valid_r && rd0_req_bank_oh_r[g];
            wire local_rd1_sel_w = rd1_req_valid_r && rd1_req_bank_oh_r[g];
            wire local_rd_sel_w = local_rd0_sel_w || local_rd1_sel_w;
            wire [ADDR_W-1:0] local_rd_row_w = local_rd0_sel_w ?
                                                rd0_req_row_r : rd1_req_row_r;

            bbl_spad_bank_128 #(.DEPTH(DEPTH),.ADDR_W(ADDR_W)) u_bank (
                .clk(clk), .rst_n(rst_n),
                .host_valid_i(host_sel_w), .host_ready_o(bank_host_ready_w[g]),
                .host_write_i(host_write_i), .host_row_i(host_row_i),
                .host_half_i(host_half_i), .host_wdata_i(host_wdata_i),
                .host_wstrb_i(host_wstrb_i), .host_rvalid_o(bank_host_rvalid_w[g]),
                .host_rdata_o(bank_host_rdata_w[g]),
                .local_rd_valid_i(local_rd_sel_w),
                .local_rd_ready_o(bank_local_rd_ready_w[g]),
                .local_rd_row_i(local_rd_row_w),
                .local_rd_rvalid_o(bank_local_rvalid_w[g]),
                .local_rd_rdata_o(bank_local_rdata_w[g]),
                .local_wr_valid_i(local_wr_sel_w),
                .local_wr_ready_o(bank_local_wr_ready_w[g]),
                .local_wr_row_i(wr_req_row_r),
                .local_wr_data_i(wr_req_data_r),
                .local_wr_strb_i(wr_req_strb_r)
            );
        end
    endgenerate
endmodule


