// One UI-domain owner table. Offers reserve memory before crossing clocks.
// W0 releases only on its final B completion or the existing drain/abort ACK.
module vision_async_banks #(
 parameter integer TICKS_PER_MS=125000
)(
 input wire uclk,urst_n,wclk,wrst_n,nclk,nrst_n,
 input wire write_accept,write_pending,input wire [31:0] write_network_id,
 output wire write_available,output reg [7:0] write_bank,
 input wire frame_done,frame_error,input wire [7:0] frame_bank,
 input wire abort_done_toggle,
 input wire display_take,output reg latest_valid,output reg [7:0] latest_bank,
 output reg [31:0] latest_sequence,latest_stamp,
 input wire start,release_frame,
 output reg frame_valid,output reg [31:0] frame_base,frame_id,frame_stamp,frame_network_id,
 output wire fault,output reg [31:0] time_gray,
 output reg [31:0] commits,reclaimed,
 output reg display_owned,output reg [7:0] display_bank
);
 reg [31:0] ms,sub_ms,sequence_counter,last_npu_sequence;
 reg [31:0] latest_network,offer_id,offer_stamp,offer_network;
 reg [31:0] display_sequence,display_stamp,display_network;
 reg [7:0] offer_bank;
 reg write_reserved,write_offer,write_taken,abort_seen,fault_ui;
 reg request_n,release_n,offer_ui;
 reg [1:0] ustate;
 reg [2:0] nstate;
 (* ASYNC_REG="TRUE" *) reg [1:0] write_offer_w,pending_u,request_u,release_u,offer_n,fault_n;
 wire abort_event=abort_done_toggle!=abort_seen;
 wire acquire=ustate==0&&request_u[1]&&latest_valid&&
              $signed(latest_sequence-last_npu_sequence)>0;
 reg candidate_valid;
 reg [7:0] candidate;
 assign write_available=write_offer_w[1]!=write_taken;
 assign fault=fault_n[1];
 always @*begin
  candidate_valid=0;candidate=0;
  for(integer i=0;i<3;i=i+1)
   if(!candidate_valid&&!(display_owned&&display_bank==i)&&
      !(ustate==1&&offer_bank==i)&&!(latest_valid&&latest_bank==i))begin
    candidate_valid=1;candidate=8'(i);
   end
  // A pending, unconsumed frame is replaceable; displayed/pinned data is not.
  if(!candidate_valid&&pending_u[1]&&latest_valid&&!(display_owned&&latest_bank==display_bank)&&
     !(ustate==1&&latest_bank==offer_bank))begin
   candidate_valid=1;candidate=latest_bank;
  end
 end
 always @(posedge wclk or negedge wrst_n)begin
  if(!wrst_n)begin write_offer_w<=0;write_taken<=0;end
  else begin
   write_offer_w<={write_offer_w[0],write_offer};
   if(write_accept&&write_available)write_taken<=write_offer_w[1];
  end
 end
 always @(posedge uclk or negedge urst_n)begin
  if(!urst_n)begin
   ms<=0;sub_ms<=0;time_gray<=0;sequence_counter<=0;last_npu_sequence<=0;
   latest_valid<=0;latest_bank<=0;latest_sequence<=0;latest_stamp<=0;latest_network<=0;
   offer_bank<=0;offer_id<=0;offer_stamp<=0;offer_network<=0;
   write_reserved<=0;write_offer<=0;write_bank<=0;abort_seen<=0;fault_ui<=0;
   pending_u<=0;request_u<=0;release_u<=0;offer_ui<=0;ustate<=0;
   display_owned<=0;display_bank<=0;display_sequence<=0;display_stamp<=0;display_network<=0;
   commits<=0;reclaimed<=0;
  end else begin
   if(sub_ms==TICKS_PER_MS-1)begin
    sub_ms<=0;ms<=ms+1;time_gray<=((ms+32'd1)>>1)^(ms+32'd1);
   end
   else sub_ms<=sub_ms+1;
   request_u<={request_u[0],request_n};release_u<={release_u[0],release_n};
   pending_u<={pending_u[0],write_pending};
   if(display_take&&latest_valid)begin
    display_owned<=1;display_bank<=latest_bank;display_sequence<=latest_sequence;
    display_stamp<=latest_stamp;display_network<=latest_network;
   end
   if(frame_done)begin
    if(!write_reserved||frame_bank!=write_bank)fault_ui<=1;
    else begin
     write_reserved<=0;
     if(!frame_error)begin
      sequence_counter<=sequence_counter+1;commits<=commits+1;
      latest_valid<=1;latest_bank<=write_bank;latest_sequence<=sequence_counter+1;
      latest_stamp<=ms;latest_network<=write_network_id;
     end
    end
   end
   if(abort_event)begin
    abort_seen<=abort_done_toggle;write_reserved<=0;
   end
   if(!fault_ui&&!write_reserved&&!frame_done&&!abort_event&&!acquire&&!display_take&&candidate_valid)begin
    write_bank<=candidate;write_reserved<=1;write_offer<=~write_offer;
    if(latest_valid&&candidate==latest_bank)begin
     // Only the current displayed complete frame remains eligible for reading.
     latest_valid<=display_owned;latest_bank<=display_bank;latest_sequence<=display_sequence;
     latest_stamp<=display_stamp;latest_network<=display_network;reclaimed<=reclaimed+1;
    end
   end
   case(ustate)
    0:if(acquire&&!fault_ui)begin
     offer_bank<=latest_bank;offer_id<=latest_sequence;offer_stamp<=latest_stamp;
     offer_network<=latest_network;last_npu_sequence<=latest_sequence;
     offer_ui<=1;ustate<=1;
    end
    1:if(release_u[1])begin offer_ui<=0;ustate<=2;end
    2:if(!request_u[1]&&!release_u[1])ustate<=0;
    default:ustate<=0;
   endcase
  end
 end
 always @(posedge nclk or negedge nrst_n)begin
  if(!nrst_n)begin
   offer_n<=0;fault_n<=0;request_n<=0;release_n<=0;nstate<=0;
   frame_valid<=0;frame_base<=0;frame_id<=0;frame_stamp<=0;frame_network_id<=0;
  end else begin
   offer_n<={offer_n[0],offer_ui};fault_n<={fault_n[0],fault_ui};
   case(nstate)
    0:if(start&&!fault)begin request_n<=1;nstate<=1;end
    1:if(offer_n[1]&&!fault)begin
     frame_base<={offer_bank,24'd0};frame_id<=offer_id;frame_stamp<=offer_stamp;
     frame_network_id<=offer_network;frame_valid<=1;nstate<=2;
    end
    2:if(release_frame&&!fault)begin release_n<=1;nstate<=3;end
    3:if(!offer_n[1])begin request_n<=0;release_n<=0;frame_valid<=0;nstate<=4;end
    4:if(!start)nstate<=0;
    default:nstate<=0;
   endcase
  end
 end
endmodule
