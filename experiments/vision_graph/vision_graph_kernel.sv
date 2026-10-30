// Fixed graph configuration is generated from a SHA-locked model manifest.
// One op owner persists until every output write response has completed.
module vision_graph_kernel #(parameter LUT_FILE="silu.mem")(
 input wire clock,reset,cmd_valid,input wire[6:0]cmd_op,
 output wire cmd_ready,done,output reg error,output reg[3:0]error_code,
 output wire rd_cmd,input wire rd_cmd_ready,output wire[31:0]rd_addr,
 output wire[8:0]rd_words,input wire rd_valid,output wire rd_ready,
 input wire[127:0]rd_data,input wire rd_last,rd_error,
 output wire wr_cmd,input wire wr_cmd_ready,output wire[31:0]wr_addr,
 output wire[8:0]wr_words,output wire wr_valid,input wire wr_ready,
 output wire[127:0]wr_data,output wire wr_last,
 input wire wr_rsp_valid,wr_rsp_error,output wire wr_rsp_ready,
 output wire obs_valid,output wire[6:0]obs_op,output wire[4:0]obs_group,
 output wire[31:0]obs_pixel,output wire[511:0]obs_raw,
 output wire[127:0]obs_quant,obs_activated,
 output wire[10:0]products,output reg[63:0]op_products,useful_products
);
 localparam IDLE=0,CONFIG=1,SEND=2,ACTIVE=3,FINISH=4,FAULT=5;
 reg[2:0]state;reg[6:0]op;reg[4:0]group;
 reg[31:0]weight,bias,dst,source;
 wire[2:0]kind;wire[15:0]h,w,sh,sw,cin,cout;
 wire[4:0]shift;wire kernel3,stride2,activation,compact;
 wire[31:0]cfg_a,cfg_b,cfg_dst,cfg_weight,cfg_bias,byte_count,src_group_bytes,dst_group_bytes;
 vision_graph_config config_rom(.op(op),.kind(kind),.h(h),.w(w),.sh(sh),.sw(sw),.cin(cin),.cout(cout),
  .shift(shift),.kernel3(kernel3),.stride2(stride2),.activation(activation),.compact(compact),
  .src(cfg_a),.src1(cfg_b),.dst(cfg_dst),.weight(cfg_weight),.bias(cfg_bias),.byte_count(byte_count),
  .src_group_bytes(src_group_bytes),.dst_group_bytes(dst_group_bytes));
 wire conv=kind==1;
 wire c_ready,c_legal,c_done,c_error,v_ready,v_done,v_error;
 wire[3:0]c_code,v_code;
 wire c_rd_cmd,c_rd_ready,c_wr_cmd,c_wr_valid,c_wr_last,c_b_ready;
 wire v_rd_cmd,v_rd_ready,v_wr_cmd,v_wr_valid,v_wr_last,v_b_ready;
 wire[31:0]c_rd_addr,c_wr_addr,v_rd_addr,v_wr_addr;
 wire[8:0]c_rd_words,c_wr_words,v_rd_words,v_wr_words;
 wire[127:0]c_wr_data,v_wr_data;
 wire source_read;wire[4:0]source_group;wire[31:0]source_offset,source_base;
 vision_graph_map source_map(.op(op),.group(source_group),.base(source_base));
 assign cmd_ready=!reset&&state==IDLE;
 assign done=!reset&&state==FINISH&&!error;
 assign rd_cmd=conv?c_rd_cmd:v_rd_cmd;assign rd_addr=conv?c_rd_addr:v_rd_addr;
 assign rd_words=conv?c_rd_words:v_rd_words;assign rd_ready=conv?c_rd_ready:v_rd_ready;
 assign wr_cmd=conv?c_wr_cmd:v_wr_cmd;assign wr_addr=conv?c_wr_addr:v_wr_addr;
 assign wr_words=conv?c_wr_words:v_wr_words;assign wr_valid=conv?c_wr_valid:v_wr_valid;
 assign wr_data=conv?c_wr_data:v_wr_data;assign wr_last=conv?c_wr_last:v_wr_last;
 assign wr_rsp_ready=conv?c_b_ready:v_b_ready;
 assign obs_op=op;assign obs_group=group;
 vision_rowtile_core #(.LUT_FILE(LUT_FILE)) tile(
  .clock(clock),.reset(reset),.cmd_valid(state==SEND&&conv),.cmd_ready(c_ready),.cmd_legal(c_legal),
  .cfg_h(sh),.cfg_w(sw),.cfg_oh(h),.cfg_ow(w),.cfg_cin(cin),.cfg_y(16'd0),.cfg_rows(h),
  .cfg_n(5'd16),.cfg_shift(shift),.cfg_kernel3(kernel3),.cfg_stride2(stride2),
  .cfg_activation(activation),.cfg_compact(compact),.cfg_group_offset(16'd0),.cfg_src(32'd0),
  .cfg_weight(weight),.cfg_bias(bias),.cfg_dst(dst),.source_group_base(source_base),
  .rd_cmd(c_rd_cmd),.rd_cmd_ready(rd_cmd_ready&&conv),.rd_addr(c_rd_addr),.rd_words(c_rd_words),
  .rd_source(source_read),.rd_group(source_group),.rd_source_offset(source_offset),
  .rd_valid(rd_valid&&conv),.rd_ready(c_rd_ready),.rd_data(rd_data),.rd_last(rd_last),.rd_error(rd_error),
  .wr_cmd(c_wr_cmd),.wr_cmd_ready(wr_cmd_ready&&conv),.wr_addr(c_wr_addr),.wr_words(c_wr_words),
  .wr_valid(c_wr_valid),.wr_ready(wr_ready&&conv),.wr_data(c_wr_data),.wr_last(c_wr_last),
  .wr_rsp_valid(wr_rsp_valid&&conv),.wr_rsp_error(wr_rsp_error),.wr_rsp_ready(c_b_ready),
  .done(c_done),.error(c_error),.error_code(c_code),.obs_valid(obs_valid),.obs_pixel(obs_pixel),
  .obs_raw(obs_raw),.obs_quant(obs_quant),.obs_activated(obs_activated),
  .cycles(),.feed_ticks(),.useful_products(),.active_products(products),.read_bytes(),.write_bytes(),.read_commands(),.write_commands(),.read_wait(),.write_wait());
 vision_vector_ops vector_unit(
  .clock(clock),.reset(reset),.cmd_valid(state==SEND&&!conv),.cmd_ready(v_ready),
  .cfg_kind(kind),.cfg_h(h),.cfg_w(w),.cfg_src_w(sw),.cfg_a(source),.cfg_b(cfg_b),.cfg_dst(dst),
  .cfg_bytes(kind==2?byte_count:dst_group_bytes),
  .rd_cmd(v_rd_cmd),.rd_cmd_ready(rd_cmd_ready&&!conv),.rd_addr(v_rd_addr),.rd_words(v_rd_words),
  .rd_valid(rd_valid&&!conv),.rd_ready(v_rd_ready),.rd_data(rd_data),.rd_last(rd_last),.rd_error(rd_error),
  .wr_cmd(v_wr_cmd),.wr_cmd_ready(wr_cmd_ready&&!conv),.wr_addr(v_wr_addr),.wr_words(v_wr_words),
  .wr_valid(v_wr_valid),.wr_ready(wr_ready&&!conv),.wr_data(v_wr_data),.wr_last(v_wr_last),
  .wr_rsp_valid(wr_rsp_valid&&!conv),.wr_rsp_error(wr_rsp_error),.wr_rsp_ready(v_b_ready),
  .done(v_done),.error(v_error),.error_code(v_code),.cycles(),.read_bytes(),.write_bytes());
 always@(posedge clock)begin
  if(reset)begin op_products<=0;useful_products<=0;end
  else begin
   if(cmd_valid&&cmd_ready)op_products<=0;
   else op_products<=op_products+{53'd0,products};
   useful_products<=useful_products+{53'd0,products};
  end
  if(reset)begin state<=IDLE;op<=0;group<=0;weight<=0;bias<=0;dst<=0;source<=0;error<=0;error_code<=0;end
  else case(state)
   IDLE:if(cmd_valid)begin
    if(cmd_op>=74)begin state<=FAULT;error<=1;error_code<=1;end
    else begin op<=cmd_op;group<=0;state<=CONFIG;end
   end
   CONFIG:begin weight<=cfg_weight;bias<=cfg_bias;dst<=cfg_dst;source<=cfg_a;state<=SEND;end
   SEND:begin
    if((conv&&c_ready)||(!conv&&v_ready))state<=ACTIVE;
   end
   ACTIVE:if(conv?c_error:v_error)begin error<=1;error_code<=conv?c_code:v_code;state<=FAULT;end
   else if(conv?c_done:v_done)begin
    if(kind==2||({11'd0,group}<<4)+16>=cout)state<=FINISH;
    else begin group<=group+1;weight<=weight+32'h20000;bias<=bias+64;dst<=dst+dst_group_bytes;source<=source+src_group_bytes;state<=SEND;end
   end
   FINISH:state<=IDLE;
   FAULT:state<=FAULT;
   default:begin state<=FAULT;error<=1;error_code<=6;end
  endcase
 end
endmodule
