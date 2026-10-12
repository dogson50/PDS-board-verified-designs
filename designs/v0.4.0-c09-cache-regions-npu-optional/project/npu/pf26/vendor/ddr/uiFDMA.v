`timescale 1ns/1ps
module uiFDMA#
(
parameter  integer         M_AXI_B2B_SET			= 1		    ,
parameter  integer         M_AXI_ID_WIDTH			= 16		,
parameter  integer         M_AXI_ID			        = 0		    ,
parameter  integer         M_AXI_ADDR_WIDTH			= 32		,
parameter  integer         M_AXI_DATA_WIDTH			= 64		,
parameter  integer		   M_AXI_MAX_BURST_LEN      = 16
)
(
input   wire [M_AXI_ADDR_WIDTH-1 : 0]      I_fdma_waddr          ,
input                                      I_fdma_wareq          ,
input   wire [15 : 0]                      I_fdma_wsize          ,
output                                     O_fdma_wbusy          ,

input   wire [M_AXI_DATA_WIDTH-1 :0]       I_fdma_wdata		     ,
output  wire                               O_fdma_wvalid         ,
input	wire                               I_fdma_wready		 ,

input   wire [M_AXI_ADDR_WIDTH-1 : 0]      I_fdma_raddr          ,
input                                      I_fdma_rareq          ,
input   wire [15 : 0]                      I_fdma_rsize          ,
output                                     O_fdma_rbusy          ,

output  wire [M_AXI_DATA_WIDTH-1 :0]       O_fdma_rdata		     ,
output  wire                               O_fdma_rvalid         ,
input	wire                               I_fdma_rready		 ,


input 	wire  								M_AXI_ACLK			,
input 	wire  								M_AXI_ARESETN		,
output 	wire [M_AXI_ID_WIDTH-1 : 0]		    M_AXI_AWID			,
output 	wire [M_AXI_ADDR_WIDTH-1 : 0] 	    M_AXI_AWADDR		,
output 	wire [7 : 0]						M_AXI_AWLEN			,
output 	wire [2 : 0] 						M_AXI_AWSIZE		,
output 	wire [1 : 0] 						M_AXI_AWBURST		,
output 	wire  								M_AXI_AWLOCK		,
output 	wire [3 : 0] 						M_AXI_AWCACHE		,
output 	wire [2 : 0] 						M_AXI_AWPROT		,
output 	wire [3 : 0] 						M_AXI_AWQOS			,
output 	wire  								M_AXI_AWVALID		,
input	wire  								M_AXI_AWREADY		,
output  wire [M_AXI_ID_WIDTH-1 : 0] 		M_AXI_WID			,
output  wire [M_AXI_DATA_WIDTH-1 : 0] 	    M_AXI_WDATA			,
output  wire [M_AXI_DATA_WIDTH/8-1 : 0] 	M_AXI_WSTRB			,
output  wire  								M_AXI_WLAST			,
output  wire  								M_AXI_WVALID		,
input   wire  								M_AXI_WREADY		,
input   wire [M_AXI_ID_WIDTH-1 : 0] 		M_AXI_BID			,
input   wire [1 : 0] 						M_AXI_BRESP			,
input   wire  								M_AXI_BVALID		,
output  wire  								M_AXI_BREADY		,
output  wire [M_AXI_ID_WIDTH-1 : 0] 		M_AXI_ARID			,

output  wire [M_AXI_ADDR_WIDTH-1 : 0] 	    M_AXI_ARADDR		,
output  wire [7 : 0] 						M_AXI_ARLEN			,
output  wire [2 : 0] 						M_AXI_ARSIZE		,
output  wire [1 : 0] 						M_AXI_ARBURST		,
output  wire  								M_AXI_ARLOCK		,
output  wire [3 : 0] 						M_AXI_ARCACHE		,
output  wire [2 : 0] 						M_AXI_ARPROT		,
output  wire [3 : 0] 						M_AXI_ARQOS			,
output  wire  								M_AXI_ARVALID		,
input   wire  								M_AXI_ARREADY		,
input   wire [M_AXI_ID_WIDTH-1 : 0] 		M_AXI_RID			,
input   wire [M_AXI_DATA_WIDTH-1 : 0] 	    M_AXI_RDATA			,
input   wire [1 : 0] 						M_AXI_RRESP			,
input   wire  								M_AXI_RLAST			,
input   wire  								M_AXI_RVALID		,
output  wire  								M_AXI_RREADY
	);

// F02 protocol-correct compatibility implementation in the validation fork.
// Original uiFDMA is preserved byte-for-byte in vendor/ddr_original.
// One outstanding burst/direction; valid/last do not depend on ready;
// 4 KiB splitting, reset, and write busy include the final BRESP handshake.
localparam integer BYTES=M_AXI_DATA_WIDTH/8;
localparam integer SIZE=$clog2(BYTES);
localparam [1:0] IDLE=0,ADDR=1,DATA=2,RESP=3;
reg[1:0] ws,rs;
reg[M_AXI_ADDR_WIDTH-1:0] wa,ra;
reg[15:0] wl,rl;
reg[8:0] wb,rb,wi,ri;
function automatic[8:0] burst_len;
 input[15:0] left;
 input[M_AXI_ADDR_WIDTH-1:0] addr;
 integer n,page_left;
 begin
  n=left;if(n>M_AXI_MAX_BURST_LEN)n=M_AXI_MAX_BURST_LEN;
  if(n>256)n=256;
  page_left=(4096-{20'd0,addr[11:0]})/BYTES;
  if(n>page_left)n=page_left;
  burst_len=n[8:0];
 end
endfunction
assign O_fdma_wbusy=ws!=IDLE;
assign O_fdma_rbusy=rs!=IDLE;
assign M_AXI_AWID=M_AXI_ID;
assign M_AXI_AWADDR=wa;
assign M_AXI_AWLEN=wb-1'b1;
assign M_AXI_AWSIZE=SIZE;
assign M_AXI_AWBURST=2'b01;
assign M_AXI_AWLOCK=0;assign M_AXI_AWCACHE=4'b0010;
assign M_AXI_AWPROT=0;assign M_AXI_AWQOS=0;
assign M_AXI_AWVALID=ws==ADDR;
assign M_AXI_WID=M_AXI_ID;
assign M_AXI_WDATA=I_fdma_wdata;
assign M_AXI_WSTRB={BYTES{1'b1}};
assign M_AXI_WVALID=(ws==DATA)&&I_fdma_wready;
assign M_AXI_WLAST=(ws==DATA)&&(wi+1'b1==wb);
assign O_fdma_wvalid=M_AXI_WVALID&&M_AXI_WREADY;
assign M_AXI_BREADY=ws==RESP;
assign M_AXI_ARID=M_AXI_ID;
assign M_AXI_ARADDR=ra;
assign M_AXI_ARLEN=rb-1'b1;
assign M_AXI_ARSIZE=SIZE;
assign M_AXI_ARBURST=2'b01;
assign M_AXI_ARLOCK=0;assign M_AXI_ARCACHE=4'b0010;
assign M_AXI_ARPROT=0;assign M_AXI_ARQOS=0;
assign M_AXI_ARVALID=rs==ADDR;
assign M_AXI_RREADY=(rs==DATA)&&I_fdma_rready;
assign O_fdma_rdata=M_AXI_RDATA;
assign O_fdma_rvalid=M_AXI_RVALID&&M_AXI_RREADY;
always@(posedge M_AXI_ACLK)begin
 if(!M_AXI_ARESETN)begin
  ws<=IDLE;rs<=IDLE;wa<=0;ra<=0;wl<=0;rl<=0;wb<=0;rb<=0;wi<=0;ri<=0;
 end else begin
  case(ws)
   IDLE: if(I_fdma_wareq&&I_fdma_wsize!=0)begin
    wa<=I_fdma_waddr;wl<=I_fdma_wsize;wb<=burst_len(I_fdma_wsize,I_fdma_waddr);wi<=0;ws<=ADDR;
   end
   ADDR: if(M_AXI_AWREADY)ws<=DATA;
   DATA: if(O_fdma_wvalid)begin
    if(wi+1'b1==wb)ws<=RESP;else wi<=wi+1'b1;
   end
   RESP: if(M_AXI_BVALID)begin
    if(wl<=wb)begin wl<=0;ws<=IDLE;end
    else begin
     wl<=wl-wb;wa<=wa+wb*BYTES;wb<=burst_len(wl-wb,wa+wb*BYTES);wi<=0;ws<=ADDR;
    end
   end
  endcase
  case(rs)
   IDLE: if(I_fdma_rareq&&I_fdma_rsize!=0)begin
    ra<=I_fdma_raddr;rl<=I_fdma_rsize;rb<=burst_len(I_fdma_rsize,I_fdma_raddr);ri<=0;rs<=ADDR;
   end
   ADDR: if(M_AXI_ARREADY)rs<=DATA;
   DATA: if(O_fdma_rvalid)begin
    if(ri+1'b1==rb)begin
     if(rl<=rb)begin rl<=0;rs<=IDLE;end
     else begin
      rl<=rl-rb;ra<=ra+rb*BYTES;rb<=burst_len(rl-rb,ra+rb*BYTES);ri<=0;rs<=ADDR;
     end
    end else ri<=ri+1'b1;
   end
  endcase
 end
end
`ifndef SYNTHESIS
always@(posedge M_AXI_ACLK)if(M_AXI_ARESETN)begin
 if(O_fdma_rvalid&&(M_AXI_RLAST !== (ri+1'b1==rb)))$fatal(1,"FDMA RLAST/count mismatch");
 if(M_AXI_BVALID&&M_AXI_BREADY&&M_AXI_BID!=M_AXI_ID)$fatal(1,"FDMA unexpected BID");
 if(M_AXI_RVALID&&M_AXI_RREADY&&M_AXI_RID!=M_AXI_ID)$fatal(1,"FDMA unexpected RID");
end
`endif
endmodule
