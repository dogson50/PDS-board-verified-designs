`timescale 1ns/1ps
module bbl_load_engine64 #(
    parameter integer BANK_W = 3,
    parameter integer ADDR_W = 8
) (
    input  wire                 clk,
    input  wire                 rst_n,

    input  wire                 cmd_valid_i,
    output wire                 cmd_ready_o,
    input  wire [7:0]           cmd_tag_i,
    input  wire [BANK_W-1:0]    cmd_dst_bank_i,
    input  wire [ADDR_W-1:0]    cmd_dst_base_i,
    input  wire [31:0]          cmd_ext_addr_i,
    input  wire [15:0]          cmd_byte_count_i,

    output wire                 dma_rd_cmd_valid_o,
    input  wire                 dma_rd_cmd_ready_i,
    output wire [31:0]          dma_rd_cmd_addr_o,
    output wire [15:0]          dma_rd_cmd_bytes_o,

    input  wire                 dma_rd_data_valid_i,
    output wire                 dma_rd_data_ready_o,
    input  wire [63:0]          dma_rd_data_i,
    input  wire [7:0]           dma_rd_keep_i,
    input  wire                 dma_rd_last_i,
    // Error indication aligned with an accepted read-data beat.  The engine
    // still drains through LAST, then reports status=2 for this command only.
    input  wire                 dma_rd_error_i,

    output wire                 spad_wr_valid_o,
    input  wire                 spad_wr_ready_i,
    output wire [BANK_W-1:0]    spad_wr_bank_o,
    output wire [ADDR_W-1:0]    spad_wr_row_o,
    output wire                 spad_wr_half_o,
    output wire [63:0]          spad_wr_data_o,
    output wire [7:0]           spad_wr_strb_o,

    output wire                 done_valid_o,
    input  wire                 done_ready_i,
    output wire [7:0]           done_tag_o,
    output wire [1:0]           done_status_o,
    output wire                 busy_o
);
    localparam [1:0] S_IDLE=2'd0,S_CMD=2'd1,S_DATA=2'd2,S_DONE=2'd3;

    function automatic [7:0] final_keep_from_count;
        input [2:0] byte_remainder;
        begin
            case (byte_remainder)
                3'd0: final_keep_from_count = 8'hff;
                3'd1: final_keep_from_count = 8'h01;
                3'd2: final_keep_from_count = 8'h03;
                3'd3: final_keep_from_count = 8'h07;
                3'd4: final_keep_from_count = 8'h0f;
                3'd5: final_keep_from_count = 8'h1f;
                3'd6: final_keep_from_count = 8'h3f;
                default: final_keep_from_count = 8'h7f;
            endcase
        end
    endfunction

    reg [1:0] state_r;
    reg [7:0] tag_r;
    reg [BANK_W-1:0] bank_r;
    reg [ADDR_W-1:0] base_r;
    reg [31:0] ext_addr_r;
    reg [15:0] byte_count_r;
    reg [12:0] beat_index_r;
    reg [12:0] beats_left_r;
    reg        expected_last_r;
    reg [7:0]  final_keep_r;
    reg [1:0] status_r;

    wire cmd_fire_w = cmd_valid_i && cmd_ready_o;
    wire dma_cmd_fire_w = dma_rd_cmd_valid_o && dma_rd_cmd_ready_i;
    wire data_fire_w = dma_rd_data_valid_i && dma_rd_data_ready_o;
    wire done_fire_w = done_valid_o && done_ready_i;
    // R2c: all packet-tail fields are registered before the data beat
    // arrives.  The status path is now only two field compares plus an OR.
    wire [7:0] expected_keep_w = expected_last_r ? final_keep_r : 8'hff;

    assign cmd_ready_o = (state_r == S_IDLE);
    assign dma_rd_cmd_valid_o = (state_r == S_CMD);
    assign dma_rd_cmd_addr_o = ext_addr_r;
    assign dma_rd_cmd_bytes_o = byte_count_r;

    assign spad_wr_valid_o = (state_r == S_DATA) && dma_rd_data_valid_i;
    assign dma_rd_data_ready_o = (state_r == S_DATA) && spad_wr_ready_i;
    assign spad_wr_bank_o = bank_r;
    assign spad_wr_row_o = base_r + beat_index_r[ADDR_W:1];
    assign spad_wr_half_o = beat_index_r[0];
    assign spad_wr_data_o = dma_rd_data_i;
    assign spad_wr_strb_o = dma_rd_keep_i;

    assign done_valid_o = (state_r == S_DONE);
    assign done_tag_o = tag_r;
    assign done_status_o = status_r;
    assign busy_o = (state_r != S_IDLE);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state_r <= S_IDLE;
            tag_r <= 8'b0;
            bank_r <= {BANK_W{1'b0}};
            base_r <= {ADDR_W{1'b0}};
            ext_addr_r <= 32'b0;
            byte_count_r <= 16'b0;
            beat_index_r <= 13'b0;
            beats_left_r <= 13'b0;
            expected_last_r <= 1'b0;
            final_keep_r <= 8'hff;
            status_r <= 2'b0;
        end else begin
            case (state_r)
                S_IDLE: if (cmd_fire_w) begin
                    tag_r <= cmd_tag_i;
                    bank_r <= cmd_dst_bank_i;
                    base_r <= cmd_dst_base_i;
                    ext_addr_r <= cmd_ext_addr_i;
                    byte_count_r <= cmd_byte_count_i;
                    beat_index_r <= 13'b0;
                    beats_left_r <= ({1'b0,cmd_byte_count_i} + 7) >> 3;
                    expected_last_r <= (cmd_byte_count_i <= 16'd8);
                    final_keep_r <= final_keep_from_count(cmd_byte_count_i[2:0]);
                    status_r <= 2'b0;
                    state_r <= S_CMD;
                end
                S_CMD: if (dma_cmd_fire_w) state_r <= S_DATA;
                S_DATA: if (data_fire_w) begin
                    if (dma_rd_error_i ||
                        (dma_rd_keep_i != expected_keep_w) ||
                        (dma_rd_last_i != expected_last_r))
                        status_r <= 2'd2;
                    if (expected_last_r || dma_rd_last_i)
                        state_r <= S_DONE;
                    else begin
                        beat_index_r <= beat_index_r + 1'b1;
                        beats_left_r <= beats_left_r - 1'b1;
                        expected_last_r <= (beats_left_r == 13'd2);
                    end
                end
                S_DONE: if (done_fire_w) state_r <= S_IDLE;
                default: state_r <= S_IDLE;
            endcase
        end
    end
endmodule

`timescale 1ns/1ps
// Private layer-B packet reuse. The caller owns layer input through completion,
// bypasses every potentially aliased layer, and carries reuse/epoch with commands.
// RAW/ineligible commands keep the original combinational command/data path.
module bbl_weight_packet_reuse64 #(
 parameter integer ENTRIES=32,
 parameter integer SLOT_W=$clog2(ENTRIES)
)(
 input wire clk,rst_n,kill_i,live_epoch_i,
 input wire cmd_valid_i,output wire cmd_ready_o,
 input wire [31:0]cmd_addr_i,input wire [15:0]cmd_bytes_i,
 input wire cmd_reuse_i,cmd_epoch_i,
 output wire data_valid_o,input wire data_ready_i,
 output wire [63:0]data_o,output wire [7:0]keep_o,
 output wire last_o,error_o,
 output wire dma_cmd_valid_o,input wire dma_cmd_ready_i,
 output wire [31:0]dma_addr_o,output wire [15:0]dma_bytes_o,
 input wire dma_valid_i,output wire dma_ready_o,
 input wire [63:0]dma_data_i,input wire [7:0]dma_keep_i,
 input wire dma_last_i,dma_error_i
);
 localparam IDLE=0,MATCH=1,SELECT=2,MISS_CMD=3,MISS_DATA=4,BYPASS_DATA=5,HIT=6;
 reg [2:0]state_r;
 reg [31:0]addr_r;
 reg [15:0]bytes_r;
 reg epoch_r,fill_killed_r,bad_r;
 reg [9:0]words_r,issue_pos_r;
 reg [12:0]fill_pos_r;
 reg [7:0]final_keep_r;
 reg [SLOT_W-1:0]slot_r;
 reg [ENTRIES-1:0]valid_r,match_r;
 reg [31:0]tag_addr_r[0:ENTRIES-1];
 reg [15:0]tag_bytes_r[0:ENTRIES-1];
 reg tag_epoch_r[0:ENTRIES-1];
 reg [SLOT_W-1:0]rank_r[0:ENTRIES-1];
 (* syn_ramstyle="block_ram" *) reg [63:0]mem[0:ENTRIES*512-1];
 reg [63:0]read_q,payload_r;
 reg read_valid_r,payload_valid_r,read_last_r,payload_last_r;
 reg [7:0]read_keep_r,payload_keep_r;
 wire [32:0]cmd_end_w={1'b0,cmd_addr_i}+{17'd0,cmd_bytes_i};
 wire qualify_w=cmd_reuse_i && cmd_epoch_i==live_epoch_i && !kill_i &&
  cmd_bytes_i!=0 && cmd_bytes_i<=4096 && cmd_addr_i[2:0]==0 && cmd_end_w<=33'h040000000;
 assign cmd_ready_o=(state_r==IDLE)&&(qualify_w?1'b1:dma_cmd_ready_i);
 assign dma_cmd_valid_o=(state_r==MISS_CMD)||((state_r==IDLE)&&cmd_valid_i&&!qualify_w);
 assign dma_addr_o=(state_r==MISS_CMD)?addr_r:cmd_addr_i;
 assign dma_bytes_o=(state_r==MISS_CMD)?bytes_r:cmd_bytes_i;
 wire passthrough_w=state_r==MISS_DATA||state_r==BYPASS_DATA;
 assign data_valid_o=passthrough_w?dma_valid_i:((state_r==HIT)&&payload_valid_r);
 assign data_o=passthrough_w?dma_data_i:payload_r;
 assign keep_o=passthrough_w?dma_keep_i:payload_keep_r;
 assign last_o=passthrough_w?dma_last_i:payload_last_r;
 assign error_o=passthrough_w?dma_error_i:1'b0;
 assign dma_ready_o=passthrough_w&&data_ready_i;
 wire payload_ready_w=!payload_valid_r||data_ready_i;
 wire read_ready_w=!read_valid_r||payload_ready_w;
 wire read_issue_w=state_r==HIT && issue_pos_r<words_r && read_ready_w;
 wire [ENTRIES-1:0]usable_match_w=match_r&valid_r&{ENTRIES{!kill_i&&!fill_killed_r&&epoch_r==live_epoch_i}};
 wire [ENTRIES-1:0]invalid_w=~valid_r;
 wire [ENTRIES-1:0]invalid_first_w,oldest_w,select_w;
 genvar entry,bit_index;
 generate for(entry=0;entry<ENTRIES;entry=entry+1)begin:g_select
  // Constant prefix reductions and one-hot encoding; no variable priority chain.
  assign invalid_first_w[entry]=invalid_w[entry]&&!(|(invalid_w&(({{(ENTRIES-1){1'b0}},1'b1}<<entry)-1'b1)));
  assign oldest_w[entry]=(rank_r[entry]==ENTRIES-1);
 end endgenerate
 assign select_w=(|usable_match_w)?usable_match_w:((|invalid_w)?invalid_first_w:oldest_w);
 wire [SLOT_W-1:0]selected_slot_w;
 generate for(bit_index=0;bit_index<SLOT_W;bit_index=bit_index+1)begin:g_encode
  wire [ENTRIES-1:0]lanes;
  for(entry=0;entry<ENTRIES;entry=entry+1)begin:g_lane
   assign lanes[entry]=((entry>>bit_index)&1)?select_w[entry]:1'b0;
  end
  assign selected_slot_w[bit_index]=|lanes;
 end endgenerate
 wire fill_fire_w=state_r==MISS_DATA&&dma_valid_i&&data_ready_i;
 wire expected_last_w=fill_pos_r+1'b1==words_r;
 wire [7:0]expected_keep_w=expected_last_w?final_keep_r:8'hff;
 wire good_tail_w=expected_last_w&&dma_last_i&&!dma_error_i&&dma_keep_i==expected_keep_w&&!bad_r;
 integer i;
 // One synchronous RAM read and one write. State ownership forbids collisions.
 always @(posedge clk)begin
  if(rst_n&&read_issue_w)read_q<=mem[{slot_r,issue_pos_r[8:0]}];
  if(rst_n&&fill_fire_w&&!fill_killed_r&&!kill_i&&fill_pos_r<512)
   mem[{slot_r,fill_pos_r[8:0]}]<=dma_data_i;
 end
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)begin
   state_r<=IDLE;addr_r<=0;bytes_r<=0;epoch_r<=0;fill_killed_r<=0;bad_r<=0;
   words_r<=0;fill_pos_r<=0;issue_pos_r<=0;final_keep_r<=0;slot_r<=0;
   valid_r<=0;match_r<=0;read_valid_r<=0;payload_valid_r<=0;
   read_last_r<=0;payload_last_r<=0;read_keep_r<=0;payload_keep_r<=0;payload_r<=0;
   for(i=0;i<ENTRIES;i=i+1)begin tag_addr_r[i]<=0;tag_bytes_r[i]<=0;tag_epoch_r[i]<=0;rank_r[i]<=i;end
  end else begin
   case(state_r)
    IDLE:begin
     read_valid_r<=0;payload_valid_r<=0;
     if(cmd_valid_i&&cmd_ready_o)begin
      addr_r<=cmd_addr_i;bytes_r<=cmd_bytes_i;epoch_r<=cmd_epoch_i;
      words_r<=({1'b0,cmd_bytes_i}+17'd7)>>3;fill_pos_r<=0;issue_pos_r<=0;
      final_keep_r<=cmd_bytes_i[2:0]==0?8'hff:(8'hff>>(8-cmd_bytes_i[2:0]));
      fill_killed_r<=0;bad_r<=0;
      state_r<=qualify_w?MATCH:BYPASS_DATA;
     end
    end
    MATCH:begin
     for(i=0;i<ENTRIES;i=i+1)match_r[i]<=valid_r[i]&&tag_addr_r[i]==addr_r&&tag_bytes_r[i]==bytes_r&&tag_epoch_r[i]==epoch_r;
     state_r<=SELECT;
    end
    SELECT:begin
     slot_r<=selected_slot_w;
     if(|usable_match_w)begin
      state_r<=HIT;
      for(i=0;i<ENTRIES;i=i+1)if(rank_r[i]<rank_r[selected_slot_w])rank_r[i]<=rank_r[i]+1'b1;
      rank_r[selected_slot_w]<=0;
     end else begin
      valid_r[selected_slot_w]<=0;state_r<=MISS_CMD;
     end
    end
    MISS_CMD:if(dma_cmd_ready_i)state_r<=MISS_DATA;
    MISS_DATA:if(fill_fire_w)begin
     if(dma_error_i||dma_keep_i!=expected_keep_w||dma_last_i!=expected_last_w)bad_r<=1;
     if(expected_last_w||dma_last_i)begin
      state_r<=IDLE;
      if(good_tail_w&&!fill_killed_r&&!kill_i&&epoch_r==live_epoch_i)begin
       valid_r[slot_r]<=1;tag_addr_r[slot_r]<=addr_r;tag_bytes_r[slot_r]<=bytes_r;tag_epoch_r[slot_r]<=epoch_r;
       for(i=0;i<ENTRIES;i=i+1)if(rank_r[i]<rank_r[slot_r])rank_r[i]<=rank_r[i]+1'b1;
       rank_r[slot_r]<=0;
      end
     end else fill_pos_r<=fill_pos_r+1'b1;
    end
    BYPASS_DATA:if(dma_valid_i&&data_ready_i)begin
     if(fill_pos_r+1'b1==(({1'b0,bytes_r}+17'd7)>>3)||dma_last_i)state_r<=IDLE;
     else fill_pos_r<=fill_pos_r+1'b1;
    end
    HIT:begin
     if(payload_ready_w)begin
      payload_valid_r<=read_valid_r;
      if(read_valid_r)begin payload_r<=read_q;payload_keep_r<=read_keep_r;payload_last_r<=read_last_r;end
     end
     if(read_ready_w)read_valid_r<=read_issue_w;
     if(read_issue_w)begin
      read_last_r<=issue_pos_r+1'b1==words_r;
      read_keep_r<=(issue_pos_r+1'b1==words_r)?final_keep_r:8'hff;
      issue_pos_r<=issue_pos_r+1'b1;
     end
     if(payload_valid_r&&data_ready_i&&payload_last_r)begin state_r<=IDLE;payload_valid_r<=0;read_valid_r<=0;end
    end
    default:state_r<=IDLE;
   endcase
   // Complete packet data remains owned during a kill; only future reuse dies.
   if(kill_i)begin
    valid_r<=0;
    for(i=0;i<ENTRIES;i=i+1)rank_r[i]<=i;
    if(state_r!=IDLE)fill_killed_r<=1;
   end
  end
 end
`ifndef SYNTHESIS
 initial if(ENTRIES<2||ENTRIES>32||(1<<SLOT_W)!=ENTRIES)$fatal(1,"weight cache requires power-of-two2..32 entries");
 always @(posedge clk)if(rst_n)begin
  if(state_r==HIT&&read_issue_w&&fill_fire_w)$fatal(1,"weight cache RAM collision");
  if(state_r==SELECT&&(|usable_match_w)&&((usable_match_w&(usable_match_w-1'b1))!=0))$fatal(1,"weight cache duplicate tags");
 end
`endif
endmodule


// Conservative whole-layer B/output alias guard. Private policy only: an
// ineligible layer keeps its original DDR behavior, including malformed shapes.
module bbl_layer_weight_reuse_guard(
 input wire clk,rst_n,launch_i,
 input wire[31:0]weight_i,output_i,input wire[15:0]h_i,w_i,cout_i,
 output reg ready_o,eligible_o
);
 reg[1:0]stage_r;
 reg[31:0]weight_r,output_r;
 reg[31:0]tiles_r;
 reg[12:0]groups_r;
 reg shape_r;
 reg[49:0]b_end_r,o_end_r;
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)begin
   stage_r<=0;ready_o<=0;eligible_o<=0;weight_r<=0;output_r<=0;
   tiles_r<=0;groups_r<=0;shape_r<=0;b_end_r<=0;o_end_r<=0;
  end else if(launch_i)begin
   stage_r<=1;ready_o<=0;eligible_o<=0;
   weight_r<=weight_i;output_r<=output_i;
   tiles_r<=({16'd0,(h_i>>2)}*{16'd0,(w_i>>2)});
   groups_r<=({1'b0,cout_i}+17'd15)>>4;
   shape_r<=h_i!=0&&w_i!=0&&cout_i!=0&&h_i[1:0]==0&&w_i[1:0]==0;
  end else case(stage_r)
   1:begin
    b_end_r<={18'd0,weight_r}+({37'd0,groups_r}<<17);
    o_end_r<={18'd0,output_r}+(({18'd0,tiles_r}*{37'd0,groups_r})<<8);
    stage_r<=2;
   end
   2:begin
    eligible_o<=shape_r&&weight_r<32'h40000000&&output_r<32'h40000000&&
      b_end_r<=50'h40000000&&o_end_r<=50'h40000000&&
      !({18'd0,weight_r}<o_end_r&&{18'd0,output_r}<b_end_r);
    ready_o<=1;stage_r<=0;
   end
   default:stage_r<=0;
  endcase
 end
endmodule
