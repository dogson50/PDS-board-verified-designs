// Isolated prototype. Not connected to the production endpoint/reset tree.
module c10_frame_rearm #(
 parameter integer TIMEOUT_UI=256
)(
 input wire ui_clk,npu_clk,sys_rst_n,
 input wire request_i,results_consumed_i,dma_idle_i,mmio_idle_i,irq_cleared_i,
 input wire npu_quiescent_i,
 output wire block_new_o,quiesce_npu_o,
 output wire endpoint_ui_rst_n,endpoint_npu_rst_n,
 output reg done_o,error_o,
 output reg[31:0]generation_o
);
 localparam ACTIVE=0,DRAIN=1,RESET=2,RELEASE=3,FAULT=4;
 reg[2:0]state;
 reg[$clog2(TIMEOUT_UI+1)-1:0]timer;
 (* PAP_ASYNC_REG=1 *)reg[1:0]quiesce_sync,reset_sync;
 (* PAP_ASYNC_REG=1 *)reg[1:0]quiet_ui,seen_ui,released_ui;
 reg[2:0]reset_count;
 reg reset_seen;
 reg[1:0]release_pipe;
 wire reset_request=state==RESET;
 assign block_new_o=state!=ACTIVE;
 assign endpoint_ui_rst_n=sys_rst_n&&!reset_request;
 assign endpoint_npu_rst_n=sys_rst_n&&release_pipe[1];
 assign quiesce_npu_o=quiesce_sync[1];
 always@(posedge npu_clk or negedge sys_rst_n)begin
  if(!sys_rst_n)begin
   quiesce_sync<=0;reset_sync<=0;reset_count<=0;reset_seen<=0;release_pipe<=0;
  end else begin
   quiesce_sync<={quiesce_sync[0],block_new_o};
   reset_sync<={reset_sync[0],reset_request};
   if(reset_sync[1])begin
    release_pipe<=0;
    if(reset_count<4)reset_count<=reset_count+1'b1;
    else reset_seen<=1;
   end else begin
    reset_seen<=0;reset_count<=0;release_pipe<={release_pipe[0],1'b1};
   end
  end
 end
 always@(posedge ui_clk or negedge sys_rst_n)begin
  if(!sys_rst_n)begin quiet_ui<=0;seen_ui<=0;released_ui<=0;end
  else begin
   // The producer holds quiescent until the request is released. No pulse CDC.
   quiet_ui<={quiet_ui[0],npu_quiescent_i&&quiesce_npu_o};
   seen_ui<={seen_ui[0],reset_seen};
   released_ui<={released_ui[0],endpoint_npu_rst_n};
  end
 end
 always@(posedge ui_clk or negedge sys_rst_n)begin
  if(!sys_rst_n)begin state<=ACTIVE;timer<=0;done_o<=0;error_o<=0;generation_o<=0;end
  else begin
   done_o<=0;
   case(state)
    ACTIVE:begin
     timer<=0;
     if(request_i)begin
      if(!results_consumed_i)begin error_o<=1;state<=FAULT;end
      else state<=DRAIN;
     end
    end
    DRAIN:begin
     if(quiet_ui[1]&&dma_idle_i&&mmio_idle_i&&irq_cleared_i)begin state<=RESET;timer<=0;end
     else if(timer==TIMEOUT_UI-1)begin error_o<=1;state<=FAULT;end
     else timer<=timer+1'b1;
    end
    RESET:begin
     if(seen_ui[1])begin state<=RELEASE;timer<=0;end
     else if(timer==TIMEOUT_UI-1)begin error_o<=1;state<=FAULT;end
     else timer<=timer+1'b1;
    end
    RELEASE:begin
     if(released_ui[1]&&!seen_ui[1])begin
      generation_o<=generation_o+1'b1;done_o<=1;state<=ACTIVE;
     end else if(timer==TIMEOUT_UI-1)begin error_o<=1;state<=FAULT;end
     else timer<=timer+1'b1;
    end
    default:begin state<=FAULT;end
   endcase
  end
 end
endmodule
