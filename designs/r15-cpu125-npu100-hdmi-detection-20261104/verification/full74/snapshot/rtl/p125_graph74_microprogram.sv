// 36-bit differential-configuration command engine. No datapath ALU/register file.
// CPU uploads once; the existing endpoint still validates every issued command.
module p125_graph74_microprogram (
 input wire clk,rst_n,
 input wire host_wr,input wire[11:0]host_addr,input wire[31:0]host_data,
 input wire[11:0]rd_addr,output reg[31:0]rd_data,
 input wire safe_load_i,engine_error_i,input wire[7:0]events_i,
 input wire plan_locked_i,plan_complete_i,
 output reg cmd_wr,output reg[11:0]cmd_addr,output reg[31:0]cmd_data,
 // Raw post payload writes occur only in the existing DATA_WRITE state.
 // Export this exact-cycle view before the generic control/data selectors.
 output wire[4:0]endpoint_control_o,output wire endpoint_bad_write_o,
 output wire rearm_cmd_o,
 output wire post_start_o,
 output wire post_cfg_wr_o,output wire[11:0]post_cfg_addr_o,
 output wire[31:0]post_cfg_data_o,
 output reg busy_o,error_o,frame_pending_o,output reg[31:0]frames_o
);
 // events: reset-ready,start-ready,ack0-ready,op1-visible,submit-ready,
 // general-visible,post-start-ready,frame-safe. Frame-safe includes post-done.
 (* syn_ramstyle="block_ram" *)reg[35:0]program_mem[0:1023];
 reg[35:0]instruction;
 reg[9:0]pc;
 reg[10:0]length;
 reg[3:0]upload_opcode;
 reg[15:0]repeat_config,remaining;
 reg auto_repeat,stop_pending,release_pending;
 reg[11:0]bus_addr;
 reg[2:0]state;
 localparam FETCH=0,EXEC=1,DATA_FETCH=2,DATA_WRITE=3,FRAME_HOLD=4;
 // Exact original post-start event, before the generic command address/data muxes.
 // The raw DATA_WRITE term also preserves the general port truth table.
 assign post_start_o=busy_o&&!engine_error_i&&!error_o&&
     (((state==EXEC)&&pc_in_range&&(opcode==4'hc)&&(control==3'd5)&&events_i[6])||
      ((state==DATA_WRITE)&&(bus_addr==12'h600)&&instruction[0]));
 assign endpoint_control_o[0]=busy_o&&!engine_error_i&&!error_o&&
     (((state==EXEC)&&pc_in_range&&(opcode==4'hc)&&(control==3'd0)&&(events_i[0]&&events_i[1]))||
      ((state==DATA_WRITE)&&(bus_addr==12'h008)&&(instruction[31:0]==32'd1)));
 assign endpoint_control_o[1]=busy_o&&!engine_error_i&&!error_o&&
     (((state==EXEC)&&pc_in_range&&(opcode==4'hc)&&(control==3'd1)&&events_i[2])||
      ((state==DATA_WRITE)&&(bus_addr==12'h008)&&(instruction[31:0]==32'd2)));
 assign endpoint_control_o[2]=busy_o&&!engine_error_i&&!error_o&&
     (((state==EXEC)&&pc_in_range&&(opcode==4'hc)&&(control==3'd3)&&(events_i[4]&&plan_complete_i&&!plan_locked_i))||
      ((state==DATA_WRITE)&&(bus_addr==12'h008)&&(instruction[31:0]==32'd4)));
 assign endpoint_control_o[3]=busy_o&&!engine_error_i&&!error_o&&
     (((state==EXEC)&&pc_in_range&&(opcode==4'hc)&&(control==3'd4)&&events_i[5])||
      ((state==DATA_WRITE)&&(bus_addr==12'h008)&&(instruction[31:0]==32'd8)));
 assign endpoint_control_o[4]=busy_o&&!engine_error_i&&!error_o&&
     (((state==EXEC)&&pc_in_range&&(opcode==4'hc)&&(control==3'd6)&&safe_load_i)||
      ((state==DATA_WRITE)&&(bus_addr==12'h008)&&(instruction[31:0]==32'd16)));
 assign rearm_cmd_o=endpoint_control_o[4];
 assign endpoint_bad_write_o=busy_o&&!engine_error_i&&!error_o&&(state==DATA_WRITE)&&
     ((bus_addr==12'h008)?!(instruction[31:0]==1||instruction[31:0]==2||
       instruction[31:0]==4||instruction[31:0]==8||instruction[31:0]==16):
      !(bus_addr==12'h02c||bus_addr==12'h0e0||bus_addr==12'h0e4||bus_addr==12'h0e8||
        bus_addr==12'h0ec||bus_addr==12'h0f0||bus_addr==12'h0f4||
        bus_addr[11:8]==4'h6||bus_addr[11:8]==4'h1));
 assign post_cfg_wr_o=busy_o&&!engine_error_i&&!error_o&&
     (state==DATA_WRITE)&&(bus_addr[11:8]==4'h6);
 assign post_cfg_addr_o=bus_addr;
 assign post_cfg_data_o=instruction[31:0];
 wire reg_select=host_addr[11:5]==7'h04;
 wire upload=host_wr&&host_addr==12'h088;
 wire load_clear=host_wr&&host_addr==12'h080&&host_data==1;
 wire launch=host_wr&&host_addr==12'h080&&host_data==2;
 wire stop=host_wr&&host_addr==12'h080&&host_data==4;
 wire release_frame=host_wr&&host_addr==12'h080&&host_data==8;
 wire upload_allowed=!busy_o&&safe_load_i;
 wire[3:0]opcode=instruction[35:32];
 wire[2:0]control=instruction[2:0];
 reg issue,illegal;
 wire pc_in_range=({1'b0,pc}<length);
 wire next_within=({1'b0,pc}+11'd1<length);
 // Inferred synchronous read port and independent append-only write port.
 // No RAM reset: length is the validity boundary, so stale words never execute.
 always@(posedge clk)begin
  if(upload&&upload_allowed&&length<1024)
   program_mem[length[9:0]]<={upload_opcode,host_data};
  instruction<=program_mem[pc];
 end
 always@*begin
  cmd_wr=0;cmd_addr=0;cmd_data=instruction[31:0]
`ifndef SYNTHESIS
 ^32'($test$plusargs("FAULT_DATA"))
`endif
 ;issue=0;illegal=0;
  if(busy_o&&!engine_error_i&&!error_o)begin
   if(state==EXEC)begin
    if(!pc_in_range)illegal=1;
    else if(opcode<12)begin
     cmd_addr={4'h1,2'b00,opcode,2'b00};
     if(!plan_locked_i)begin cmd_wr=1;issue=1;end
    end else case(opcode)
     4'hc:begin
      cmd_addr=12'h008;
      case(control)
       0:begin cmd_data=1;issue=events_i[0]&&events_i[1];end
       1:begin cmd_data=2;issue=events_i[2];end
       2:begin cmd_addr=12'h02c;cmd_data={20'd0,instruction[19:8]};issue=1;end
       3:begin cmd_data=4;issue=events_i[4]&&plan_complete_i&&!plan_locked_i;end
       4:begin cmd_data=8;issue=events_i[5];end
       5:begin cmd_addr=12'h600;cmd_data=1;issue=events_i[6];end
       6:begin cmd_data=16;issue=safe_load_i;end
       7:begin issue=events_i[7];end
      endcase
      cmd_wr=issue&&control!=7
`ifndef SYNTHESIS
 &&!$test$plusargs("FAULT_CONTROL")
`endif
 ;
     end
     4'hd:begin
      if(instruction[31:4]!=0)illegal=1;
      else issue=events_i[instruction[2:0]]^instruction[3];
     end
     4'he:begin
      illegal=instruction[31:10]!=0||({1'b0,instruction[9:0]}>=length);
      issue=!illegal;
     end
     4'hf:begin
      // Raw writes are limited to post configuration and simulation reporting.
      // Control and plan writes must use their checked short instructions.
      illegal=instruction[31:12]!=0||instruction[1:0]!=0||
       !((instruction[11:8]==6&&instruction[7:0]>=8'h10)||(instruction[11:4]==8'h0e)||(instruction[11:4]==8'h0f))||!next_within;
      issue=!illegal;
     end
    endcase
   end else if(state==DATA_WRITE)begin
    cmd_wr=1;cmd_addr=bus_addr;issue=1;
   end
  end
 end
 always@*begin
  case(rd_addr)
   12'h080:rd_data={28'd0,stop_pending,frame_pending_o,error_o,busy_o};
   12'h08c:rd_data={15'd0,auto_repeat,repeat_config};
   12'h090:rd_data={21'd0,length};
   12'h094:rd_data=frames_o;
   12'h098:rd_data={22'd0,pc};
   default:rd_data=0;
  endcase
 end
 always@(posedge clk)begin
  if(!rst_n)begin
   pc<=0;length<=0;upload_opcode<=0;repeat_config<=1;
`ifndef SYNTHESIS
 if($test$plusargs("POISON_RESET"))remaining<=$test$plusargs("POISON_ALT")?'1:'h5a5a;
`endif
 
   auto_repeat<=0;stop_pending<=0;release_pending<=0;bus_addr<=0;
   state<=FETCH;busy_o<=0;error_o<=0;frame_pending_o<=0;frames_o<=0;
  end else begin
   if(host_wr&&reg_select)begin
    if(load_clear)begin
     if(upload_allowed)begin
      length<=0;pc<=0;error_o<=0;frame_pending_o<=0;frames_o<=0;
      stop_pending<=0;release_pending<=0;upload_opcode<=0;
     end else error_o<=1;
    end else if(launch)begin
     if(upload_allowed&&length!=0&&!error_o)begin
      busy_o<=1;pc<=0;state<=FETCH;remaining<=repeat_config;
      stop_pending<=0;release_pending<=0;frame_pending_o<=0;frames_o<=0;
     end else error_o<=1;
    end else if(stop)begin
     if(busy_o)stop_pending<=1;
    end else if(release_frame)begin
     frame_pending_o<=0;
     if(state==FRAME_HOLD&&busy_o)release_pending<=1;
    end else if(host_addr==12'h084)begin
     if(upload_allowed)upload_opcode<=host_data[3:0];else error_o<=1;
    end else if(upload)begin
     if(upload_allowed&&length<1024)length<=length+1'b1;else error_o<=1;
    end else if(host_addr==12'h08c)begin
     if(upload_allowed)begin repeat_config<=host_data[15:0];auto_repeat<=host_data[16];end
     else error_o<=1;
    end else error_o<=1;
   end
   if(busy_o)begin
    if(engine_error_i||error_o||illegal)begin busy_o<=0;error_o<=1;end
    else case(state)
     FETCH:state<=EXEC;
     EXEC:if(issue)begin
      if(opcode==4'he)begin pc<=instruction[9:0];state<=FETCH;end
      else if(opcode==4'hc&&control==7)begin
       frames_o<=frames_o+1'b1;frame_pending_o<=1;pc<=pc+1'b1;
       if(stop_pending||stop||(remaining==1))busy_o<=0;
       else if(!next_within)begin busy_o<=0;error_o<=1;end
       else begin
        if(remaining!=0)remaining<=remaining-1'b1;
        state<=FRAME_HOLD;
       end
      end else if(opcode==4'hf)begin bus_addr<=instruction[11:0];pc<=pc+1'b1;state<=DATA_FETCH;end
      else if(!next_within)begin busy_o<=0;error_o<=1;end
      else begin pc<=pc+1'b1;state<=FETCH;end
     end
     DATA_FETCH:state<=DATA_WRITE;
     DATA_WRITE:if(issue)begin
      if(!next_within)begin busy_o<=0;error_o<=1;end
      else begin pc<=pc+1'b1;state<=FETCH;end
     end
     FRAME_HOLD:if(stop_pending||stop)busy_o<=0;
      else if(auto_repeat||release_pending||release_frame)begin release_pending<=0;state<=FETCH;end
     default:begin busy_o<=0;error_o<=1;end
    endcase
   end
  end
 end
`ifndef SYNTHESIS
 reg p219_remaining_initialized=0,p219_address_initialized=0;
 integer p219_live_cycles=0,p219_address_reads=0;
 always@(posedge clk)begin
  if(!rst_n)begin p219_remaining_initialized<=0;p219_address_initialized<=0;end
  else begin
   if(launch&&upload_allowed&&length!=0&&!error_o)p219_remaining_initialized<=1;
   if(busy_o&&state==EXEC&&issue&&opcode==4'hf&&!engine_error_i&&!error_o&&!illegal)p219_address_initialized<=1;
   if(busy_o)begin
    if(!p219_remaining_initialized)$fatal(1,"P219_REMAINING_BEFORE_WRITE");
    p219_live_cycles++;
   end
   if(busy_o&&(state==DATA_FETCH||state==DATA_WRITE))begin
    if(!p219_address_initialized)$fatal(1,"P219_ADDRESS_BEFORE_WRITE");
    p219_address_reads++;
   end
  end
 end
`endif

endmodule
