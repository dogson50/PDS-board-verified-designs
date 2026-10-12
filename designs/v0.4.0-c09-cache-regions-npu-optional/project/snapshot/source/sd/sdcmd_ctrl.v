// Current-project reference copy of the SD command-line controller.
// Provenance: D:\FPGA\ARM_TD_KEIL\v_8_16\import\import\sdcmd_ctrl.v
// This module implements the native SD command protocol (CMD), including
// command CRC7 generation, response sampling, timeout reporting, and the
// open-drain command-line driver.  It is deliberately kept independent of
// AXI; an AXI register wrapper will provide the software-facing interface.
// The sdcmd port is an ordinary Verilog tri-state net and must connect to an
// external bidirectional I/O buffer at the FPGA top level.

//--------------------------------------------------------------------------------------------------------
// Module  : sdcmd_ctrl
// Type    : synthesizable, IP's sub module
// Standard: Verilog 2001 (IEEE1364-2001)
// Function: sdcmd signal control,
//           instantiated by sd_reader
//--------------------------------------------------------------------------------------------------------

module sdcmd_ctrl #(
    parameter integer SD_IO_PIPELINE = 0,
    parameter integer SD_IO_RAW_NEGEDGE = 1,
    parameter integer SD_IO_CMD_EXTRA_CYCLES = 2
) (
    input  wire         rstn,
    input  wire         clk,
    // SDcard signals (sdclk and sdcmd)
    (* syn_useioff = 1 *) output reg sdclk,
    output wire         sd_io_rise_q_o,
    output wire         sd_io_capture_early_o,
    inout  wire         sdcmd,
    // config clk freq
    input  wire  [15:0] clkdiv,
    // user input signal
    input  wire         start,
    input  wire  [15:0] precnt,
    input  wire  [ 5:0] cmd,
    input  wire  [31:0] arg,
    // user output signal
    output reg          busy,
    output reg          done,
    output reg          timeout,
    output reg          syntaxe,
    output wire  [31:0] resparg
);


initial {busy, done, timeout, syntaxe} = 0;
initial sdclk = 1'b0;

localparam [7:0] TIMEOUT = 8'd250;

// Store native active-high tristate control so the pad T pin connects directly
// to its register, rather than through an inversion that prevents TFF packing.
(* syn_useioff = 1 *) reg sdcmd_t = 1'b1;
wire sdcmdoe = !sdcmd_t;
(* syn_useioff = 1 *) reg sdcmdout = 1'b1;

// sdcmd tri-state driver
assign sdcmd = sdcmd_t ? 1'bz : sdcmdout;
(* syn_useioff = 1 *) reg sdcmd_io_q;
wire sdcmdin = sdcmdoe ? 1'b1 : (SD_IO_PIPELINE ? sdcmd_io_q : sdcmd);

function  [6:0] CalcCrc7;
    input [6:0] crc;
    input [0:0] inbit;
//function automatic logic [6:0] CalcCrc7(input logic [6:0] crc, input logic inbit);
begin
    CalcCrc7 = ( {crc[5:0],crc[6]^inbit} ^ {3'b0,crc[6]^inbit,3'b0} );
end
endfunction

reg  [ 5:0] req_cmd = 6'd0;    // request[45:40]
reg  [31:0] req_arg = 0;       // request[39: 8]
reg  [ 6:0] req_crc = 7'd0;    // request[ 7: 1]
wire [51:0] request = {6'b111101, req_cmd, req_arg, req_crc, 1'b1};
// Serial packet storage replaces the 52-way dynamic selector feeding the
// remote CMD output IOFF. The original request/counters/CRC remain as the
// state oracle. Load during idle; shift only on original TX falling edges.
// After bit8, inject the just-completed CRC7 and end bit into the head.
reg [43:0] sd_tx_shift_q /* synthesis syn_preserve=1 */;


//struct packed {
reg         resp_st;
reg  [ 5:0] resp_cmd;
reg  [31:0] resp_arg;
//} response = 0;

assign resparg = resp_arg;

reg  [17:0] clkdivr = 18'h3FFFF;
reg  [17:0] clkcnt  = 0;
reg  [15:0] cnt1 = 0;
reg  [ 5:0] cnt2 = 6'h3F;
reg  [ 7:0] cnt3 = 0;
reg  [ 7:0] cnt4 = 8'hFF;

// Registered prediction is asserted on the logical forwarded-clock rise.
// A following negative main edge therefore captures the preceding card bit
// at +22.5ns for 200/50. Actual IO min/max delay still needs routed validation.
reg sd_io_rise_q;
assign sd_io_rise_q_o = sd_io_rise_q;
// Decode one counter step ahead at the existing positive edge, then hold
// locally from the preceding negative edge. The pulse at the sampling edge
// equals sd_io_rise_q, with a full-cycle IOFF-enable timing budget.
// Local negative-edge reset release: asynchronous assertion, two receiving
// edges before release. Only these explicit synchronizer async entries are
// excepted; their Q-to-leaf recovery/removal and all D paths remain timed.
(* PAP_ASYNC_REG = 1 *) reg sd_negrst_meta_q /* synthesis syn_preserve=1 */;
(* PAP_ASYNC_REG = 1 *) reg sd_negrst_sync_q /* synthesis syn_preserve=1 */;
always @(negedge clk or negedge rstn)
 if(!rstn) begin sd_negrst_meta_q<=1'b0;sd_negrst_sync_q<=1'b0;end
 else begin sd_negrst_meta_q<=1'b1;sd_negrst_sync_q<=sd_negrst_meta_q;end
wire sd_negrst_n=sd_negrst_sync_q;

reg sd_io_early_pos_q;
reg sd_io_capture_early_q;
always @(posedge clk or negedge rstn)
    if(!rstn) sd_io_early_pos_q <= 1'b0;
    else sd_io_early_pos_q <= clkcnt == {clkdivr[16:0],1'b0};
always @(negedge clk or negedge sd_negrst_n)
    if(!sd_negrst_n) sd_io_capture_early_q <= 1'b0;
    else sd_io_capture_early_q <= sd_io_early_pos_q;
assign sd_io_capture_early_o = sd_io_capture_early_q;

reg sd_io_cmd_slow_q;
always @(negedge clk or negedge sd_negrst_n)
    if(!sd_negrst_n) sd_io_cmd_slow_q <= 1'b1;
    else sd_io_cmd_slow_q <= (clkdivr != 1);
wire sd_io_cmd_capture_ce = (SD_IO_RAW_NEGEDGE != 0) ?
    (sd_io_cmd_slow_q || sd_io_capture_early_q) : ((clkdivr != 1) || sd_io_rise_q);
generate
if (SD_IO_RAW_NEGEDGE != 0) begin : g_cmd_io_negedge
    always @(negedge clk or negedge sd_negrst_n)
        if (!sd_negrst_n) sdcmd_io_q <= 1'b1;
        else if (sd_io_cmd_capture_ce) sdcmd_io_q <= sdcmd;
end else begin : g_cmd_io_posedge
    always @(posedge clk or negedge rstn)
        if (!rstn) sdcmd_io_q <= 1'b1;
        else if (sd_io_cmd_capture_ce) sdcmd_io_q <= sdcmd;
end
endgenerate
// Predict exact next counter/divider state at the existing main edge.
// SD clock/CMD IOFF data and enables use a registered one-bit event instead
// of the long divider comparator. External edge schedule is unchanged.
wire [17:0] sd_count_next_w=(clkcnt < {clkdivr[16:0],1'b1}) ? (clkcnt+18'd1) : 18'd0;
reg [17:0] sd_div_next_r;
always @* begin
 sd_div_next_r=clkdivr;
 if(clkcnt==18'd0) sd_div_next_r={2'h0,clkdiv};
end
reg sd_fall_due_q,sd_rise_due_q;
always @(posedge clk or negedge rstn)
 if(!rstn) begin sd_fall_due_q<=0;sd_rise_due_q<=0;end
 else begin
  sd_fall_due_q <= sd_count_next_w == sd_div_next_r;
  sd_rise_due_q <= sd_count_next_w == {sd_div_next_r[16:0],1'b1};
 end
// Track the exact zero/active predicates beside their counters. This
// keeps the wide cnt1/cnt2 reductions off the remote CMD output IOFF path.
// No command, response or external edge is advanced or delayed.
reg sd_precnt_zero_q /* synthesis syn_preserve=1 */;
reg sd_tx_active_q /* synthesis syn_preserve=1 */;
always @(posedge clk or negedge rstn)
 if(!rstn) begin sd_precnt_zero_q<=1'b1;sd_tx_active_q<=1'b0;end
 else if(!busy) begin
  sd_precnt_zero_q <= (precnt == 16'd0);
  sd_tx_active_q <= 1'b1;
 end else if(!done && sd_fall_due_q) begin
  if(cnt1 != 16'd0) sd_precnt_zero_q <= (cnt1 == 16'd1);
  else if(cnt2 != 6'h3f) sd_tx_active_q <= (cnt2 != 6'd0);
 end

always @(posedge clk or negedge rstn)
 if(!rstn) sd_tx_shift_q<={6'b111101,6'b0,32'b0};
 else if(!busy) sd_tx_shift_q<={6'b111101,cmd,arg};
 else if(!done && sd_fall_due_q && sd_precnt_zero_q && sd_tx_active_q) begin
  if(cnt2==6'd8)
   sd_tx_shift_q<={CalcCrc7(req_crc,sd_tx_shift_q[43]),1'b1,36'b0};
  else sd_tx_shift_q<={sd_tx_shift_q[42:0],1'b0};
 end
wire response_ce = sd_rise_due_q && sd_precnt_zero_q && !sd_tx_active_q;
localparam integer SD_IO_CMD_PIPE_W = (SD_IO_CMD_EXTRA_CYCLES < 1) ? 1 : SD_IO_CMD_EXTRA_CYCLES;
reg [SD_IO_CMD_PIPE_W-1:0] sd_io_response_ce_q;
always @(posedge clk or negedge rstn) begin
    if (!rstn) begin
        sd_io_rise_q <= 0;
        sd_io_response_ce_q <= 0;
    end else begin
        sd_io_rise_q <= sd_rise_due_q;
        sd_io_response_ce_q <= (sd_io_response_ce_q << 1) | response_ce;
    end
end
wire io_response_ce = (SD_IO_CMD_EXTRA_CYCLES == 0) ? response_ce : sd_io_response_ce_q[SD_IO_CMD_PIPE_W-1];
wire sample_response_ce = (SD_IO_PIPELINE && clkdivr == 1) ? io_response_ce : response_ce;


always @ (posedge clk or negedge rstn)
    if(~rstn) begin
        {busy, done, timeout, syntaxe} <= 0;
        sdclk <= 1'b0;
        {sdcmd_t, sdcmdout} <= 2'b11;
        {req_cmd, req_arg, req_crc} <= 0;
        {resp_st, resp_cmd, resp_arg} <= 0;
        clkdivr <= 18'h3FFFF;
        clkcnt  <= 0;
        cnt1 <= 0;
        cnt2 <= 6'h3F;
        cnt3 <= 0;
        cnt4 <= 8'hFF;
    end else begin
        {done, timeout, syntaxe} <= 0;
        
        clkcnt <= ( clkcnt < {clkdivr[16:0],1'b1} ) ? (clkcnt+18'd1) : 18'd0;
        
        if     (clkcnt == 18'd0)
            clkdivr <= {2'h0, clkdiv};
        
        if (sd_fall_due_q)
            sdclk <= 1'b0;
        else if (sd_rise_due_q)
            sdclk <= 1'b1;
        
        if(~busy) begin
            if(start) busy <= 1'b1;
            req_cmd <= cmd;
            req_arg <= arg;
            req_crc <= 0;
            cnt1 <= precnt;
            cnt2 <= 6'd51;
            cnt3 <= TIMEOUT;
            cnt4 <= 8'd134;
        end else if(done) begin
            busy <= 1'b0;
        end else begin
          if(sd_fall_due_q) begin
            {sdcmd_t, sdcmdout} <= 2'b11;
            if     (!sd_precnt_zero_q) begin
                cnt1 <= cnt1 - 16'd1;
            end else if(sd_tx_active_q) begin
                cnt2 <= cnt2 - 6'd1;
                {sdcmd_t, sdcmdout} <= {1'b0, sd_tx_shift_q[43]};
                if(cnt2>=8 && cnt2<48) req_crc <= CalcCrc7(req_crc, sd_tx_shift_q[43]);
            end
          end
          // Delayed receive processing can coincide with a falling edge.
          // Releasing host CMD/OE above must still happen on that edge.
          if(sample_response_ce) begin
            if(cnt3 != 8'd0) begin
                cnt3 <= cnt3 - 8'd1;
                if(~sdcmdin)
                    cnt3 <= 8'd0;
                else if(cnt3 == 8'd1)
                    {done, timeout, syntaxe} <= 3'b110;
            end else if(cnt4 != 8'hFF) begin
                cnt4 <= cnt4 - 8'd1;
                if(cnt4 >= 8'd96)
                    {resp_st, resp_cmd, resp_arg} <= {resp_cmd, resp_arg, sdcmdin};
                if(cnt4 == 8'd0) begin
                    {done, timeout} <= 2'b10;
                    syntaxe <= resp_st || ((resp_cmd!=req_cmd) && (resp_cmd!=6'h3F) && (resp_cmd!=6'd0));
                end
            end
          end
        end
    end

endmodule
