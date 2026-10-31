// Pause admission, wait for real W0 completion/abort ACK, then hold its bank.
// Request/offer/release are four-phase levels. Bundled metadata stays stable
// for the entire offer, including both destination synchronizer cycles.
module vision_video_lease #(
 parameter integer WAIT_LIMIT=125000000
)(
 input wire uclk,urst_n,nclk,nrst_n,pclk,prst_n,
 input wire frame_done,frame_error,input wire [7:0] frame_buf,
 output wire pause_parser,input wire parser_quiet,
 input wire start,release_frame,
 output reg frame_valid,output reg [31:0] frame_base,frame_id,
 output wire fault,output wire busy
);
 localparam U_IDLE=0,U_WAIT=1,U_PAUSE=2,U_OFFER=3,U_RETURN=4,U_FAULT=5;
 reg [2:0] state;
 reg pause_ui,offer_ui,fault_ui;
 reg [31:0] offer_base,offer_id,capture_sequence,last_id,timer;
 reg [7:0] latest_buf;
 reg latest_valid,last_valid;
 reg request_n,release_n;
 (* ASYNC_REG="TRUE" *) reg [1:0] request_u,release_u,quiet_u;
 (* ASYNC_REG="TRUE" *) reg [1:0] pause_p,offer_n,fault_n;
 assign pause_parser=pause_p[1];
 assign fault=fault_n[1];
 assign busy=request_n||frame_valid;
 always @(posedge pclk or negedge prst_n)
  if(!prst_n)pause_p<=2'b11;else pause_p<={pause_p[0],pause_ui};
 always @(posedge uclk or negedge urst_n)begin
  if(!urst_n)begin
   state<=U_IDLE;pause_ui<=0;offer_ui<=0;fault_ui<=0;
   offer_base<=0;offer_id<=0;capture_sequence<=0;last_id<=0;timer<=0;
   latest_buf<=0;latest_valid<=0;last_valid<=0;
   request_u<=0;release_u<=0;quiet_u<=0;
  end else begin
   request_u<={request_u[0],request_n};release_u<={release_u[0],release_n};
   quiet_u<={quiet_u[0],parser_quiet};
   if(frame_done)begin
    capture_sequence<=capture_sequence+1;latest_buf<=frame_buf;
    latest_valid<=!frame_error&&frame_buf<3;
   end
   if(state==U_WAIT||state==U_PAUSE)begin
    if(timer==WAIT_LIMIT-1)begin state<=U_FAULT;pause_ui<=1;fault_ui<=1;end
    else timer<=timer+1;
   end else timer<=0;
   case(state)
    U_IDLE:if(request_u[1])state<=U_WAIT;
    U_WAIT:begin
     if(!request_u[1])state<=U_IDLE;
     else if(latest_valid&&(!last_valid||capture_sequence!=last_id))begin pause_ui<=1;state<=U_PAUSE;end
    end
    U_PAUSE:if(quiet_u[1])begin
     if(latest_valid)begin
      offer_base<={latest_buf,24'd0};offer_id<=capture_sequence;offer_ui<=1;
      last_id<=capture_sequence;last_valid<=1;state<=U_OFFER;
     end else begin pause_ui<=0;state<=U_WAIT;end
    end
    U_OFFER:begin
     if(frame_done||!request_u[1])begin state<=U_FAULT;fault_ui<=1;end
     else if(release_u[1])begin offer_ui<=0;state<=U_RETURN;end
    end
    U_RETURN:if(!request_u[1]&&!release_u[1])begin pause_ui<=0;state<=U_IDLE;end
    U_FAULT:begin pause_ui<=1;offer_ui<=0;fault_ui<=1;end
    default:begin state<=U_FAULT;pause_ui<=1;fault_ui<=1;end
   endcase
   // Timeout wins over a coincident quiet/offer transition.
   if((state==U_WAIT||state==U_PAUSE)&&timer==WAIT_LIMIT-1)begin
    state<=U_FAULT;pause_ui<=1;offer_ui<=0;fault_ui<=1;
   end
  end
 end
 reg [2:0] nstate;
 always @(posedge nclk or negedge nrst_n)begin
  if(!nrst_n)begin
   offer_n<=0;fault_n<=0;request_n<=0;release_n<=0;nstate<=0;
   frame_valid<=0;frame_base<=0;frame_id<=0;
  end else begin
   offer_n<={offer_n[0],offer_ui};fault_n<={fault_n[0],fault_ui};
   case(nstate)
    0:if(start&&!fault)begin request_n<=1;nstate<=1;end
    1:if(offer_n[1]&&!fault)begin
     frame_base<=offer_base;frame_id<=offer_id;frame_valid<=1;nstate<=2;
    end
    2:if(release_frame&&!fault)begin release_n<=1;nstate<=3;end
    3:if(!offer_n[1])begin request_n<=0;release_n<=0;frame_valid<=0;nstate<=4;end
    4:if(!start)nstate<=0;
    default:nstate<=0;
   endcase
  end
 end
endmodule
