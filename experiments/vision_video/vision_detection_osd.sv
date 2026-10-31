// CPU writes real post records through the existing NPU MMIO CDC. Staging is
// immutable from commit until the pixel-domain frame-boundary acknowledgement.
module vision_detection_osd #(
 parameter integer BOXES=8
)(
 input wire nclk,nrst_n,pclk,prst_n,
 input wire cfg_wr,input wire [11:0] cfg_addr,input wire [31:0] cfg_data,
 input wire [11:0] cfg_rd_addr,output reg [31:0] cfg_rd_data,
 input wire frame_boundary,input wire [10:0] pixel_x,pixel_y,
 input wire de_i,hs_i,vs_i,input wire [23:0] rgb_i,
 output reg de_o,hs_o,vs_o,output reg [23:0] rgb_o,
 output reg [31:0] displayed_frame_id,display_age,display_generation,
 output reg protocol_error
);
 reg [BOXES-1:0][43:0] stage;
 reg [BOXES-1:0][3:0] written;
 reg [31:0] stage_id,delivered_id,generation;
 reg [3:0] stage_count,index;
 reg opened,request,ack_p;
 (* ASYNC_REG="TRUE" *)reg [1:0] ack_n,request_p;
 wire busy=request!=ack_n[1];
 wire pending=request_p[1]!=ack_p;
 reg [BOXES-1:0][43:0] active_boxes;
 reg [3:0] active_count;
 reg valid_commit;
 reg hit;
 integer b;
 function automatic [10:0] map_x(input [31:0] raw);
  if($signed(raw)<0)map_x=0;else if(raw>640)map_x=1280;else map_x={raw[9:0],1'b0};
 endfunction
 function automatic [10:0] map_y(input [31:0] raw);
  if($signed(raw)<140)map_y=0;else if(raw>500)map_y=720;else map_y=11'((raw-140)<<1);
 endfunction
 always @*begin
  valid_commit=opened&&stage_id!=0&&stage_count<=BOXES;
  for(integer k=0;k<BOXES;k=k+1)
   if(k<stage_count&&written[k]!=4'b1111)valid_commit=0;
  case(cfg_rd_addr)
   12'h700:cfg_rd_data={29'd0,protocol_error,opened,busy};
   12'h704:cfg_rd_data=stage_id;
   12'h708:cfg_rd_data={28'd0,stage_count};
   12'h728:cfg_rd_data=delivered_id;
   12'h72c:cfg_rd_data=generation;
   default:cfg_rd_data=0;
  endcase
 end
 always @(posedge nclk or negedge nrst_n)begin
  if(!nrst_n)begin
   stage<=0;written<=0;stage_id<=0;delivered_id<=0;generation<=0;
   stage_count<=0;index<=0;opened<=0;request<=0;ack_n<=0;protocol_error<=0;
  end else begin
   ack_n<={ack_n[0],ack_p};
   if(ack_n[1]!=ack_n[0]&&request==ack_n[0])begin delivered_id<=stage_id;generation<=generation+1;end
   if(cfg_wr)begin
    if(busy)protocol_error<=1;
    else case(cfg_addr)
     12'h700:case(cfg_data)
      1:begin opened<=1;stage_count<=0;written<=0;index<=0;stage_id<=0;end
      2:if(valid_commit)begin request<=~request;opened<=0;end else protocol_error<=1;
      default:protocol_error<=1;
     endcase
     12'h704:if(opened)stage_id<=cfg_data;else protocol_error<=1;
     12'h708:if(opened&&cfg_data<=BOXES)stage_count<=cfg_data[3:0];else protocol_error<=1;
     12'h70c:if(opened&&cfg_data<BOXES)index<=cfg_data[3:0];else protocol_error<=1;
     12'h710:if(opened)begin stage[index][0+:11]<=map_x(cfg_data);written[index][0]<=1;end else protocol_error<=1;
     12'h714:if(opened)begin stage[index][11+:11]<=map_y(cfg_data);written[index][1]<=1;end else protocol_error<=1;
     12'h718:if(opened)begin stage[index][22+:11]<=map_x(cfg_data);written[index][2]<=1;end else protocol_error<=1;
     12'h71c:if(opened)begin stage[index][33+:11]<=map_y(cfg_data);written[index][3]<=1;end else protocol_error<=1;
     default:protocol_error<=1;
    endcase
   end
  end
 end
 always @*begin
  hit=0;
  for(b=0;b<BOXES;b=b+1)begin
   if(b<active_count&&active_boxes[b][0+:11]<active_boxes[b][22+:11]&&
      active_boxes[b][11+:11]<active_boxes[b][33+:11]&&
      pixel_x>=active_boxes[b][0+:11]&&pixel_x<active_boxes[b][22+:11]&&
      pixel_y>=active_boxes[b][11+:11]&&pixel_y<active_boxes[b][33+:11]&&
      (pixel_x-active_boxes[b][0+:11]<2||active_boxes[b][22+:11]-pixel_x<=2||
       pixel_y-active_boxes[b][11+:11]<2||active_boxes[b][33+:11]-pixel_y<=2))hit=1;
  end
 end
 always @(posedge pclk or negedge prst_n)begin
  if(!prst_n)begin
   request_p<=0;ack_p<=0;active_boxes<=0;active_count<=0;
   displayed_frame_id<=0;display_age<=0;display_generation<=0;
   de_o<=0;hs_o<=0;vs_o<=0;rgb_o<=0;
  end else begin
   request_p<={request_p[0],request};
   if(frame_boundary)begin
    if(pending)begin
     active_boxes<=stage;active_count<=stage_count;displayed_frame_id<=stage_id;
     ack_p<=request_p[1];display_age<=0;display_generation<=display_generation+1;
    end else if(display_age!=32'hffffffff)display_age<=display_age+1;
   end
   de_o<=de_i;hs_o<=hs_i;vs_o<=vs_i;
   rgb_o<=de_i?(hit?24'h20ff40:rgb_i):24'd0;
  end
 end
endmodule
