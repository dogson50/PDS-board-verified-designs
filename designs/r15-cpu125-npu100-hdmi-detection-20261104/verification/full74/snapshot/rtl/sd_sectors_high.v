// Current-project reference copy of the sector-read SD host.
// Provenance: D:\FPGA\ARM_TD_KEIL\v_8_16\sd_sectors_high.v
//
// This block performs card initialization and single/multiple-sector reads
// over the native SD protocol.  It exposes a byte stream for each 512-byte
// sector.  The four DAT pins are READ-ONLY inputs in this implementation;
// the controller never drives DAT[3:0].  Only CMD is bidirectional.
//
// The module is intentionally still a native SD peripheral.  AXI conversion,
// buffering, and software-visible registers belong in a separate wrapper.

module sd_sectors_high #(
    // Derive SD clock dividers from the actual SoC clock.
    parameter integer CLK_FREQ_HZ = 125_000_000,
    parameter integer SD_DATA_CLK_HZ = 6_250_000,
    // At 200/50, capture the preceding card-rising-edge data at +20ns.
    // The original fall detector captures at +15ns, before max tOD+IO/PCB.
    parameter SD_READ_PHASE_200_50 = (CLK_FREQ_HZ == 200_000_000 && SD_DATA_CLK_HZ == 50_000_000),
    parameter integer SD_IO_PIPELINE = 0,
    parameter integer SD_IO_RAW_NEGEDGE = 1,
    parameter integer SD_IO_DATA_EXTRA_CYCLES = 3,
    parameter integer SD_IO_CMD_EXTRA_CYCLES = 2,
    // Silicon defaults retain the original power-up idle-clock interval.
    parameter integer INIT_PRECLOCKS = 64000,
    parameter integer HS_TIMEOUT_CYCLES = CLK_FREQ_HZ / 10
)(
    // rstn active-low, 1:working, 0:reset
    input  wire         rstn,
    // clock
    input  wire         clk,
    // SDcard signals (connect to SDcard), this design do not use sddat1~sddat3.
    output wire         sdclk,
    inout  wire         sdcmd,
    input  wire         sddat0,// FPGA reads DAT0; this RTL never drives it
    input  wire         sddat1,// FPGA reads DAT1; this RTL never drives it
    input  wire         sddat2,// FPGA reads DAT2; this RTL never drives it
    input  wire         sddat3,// FPGA reads DAT3; this RTL never drives it
    // show card status
    output wire [ 3:0]  card_stat,         // show the sdcard initialize status
    output reg  [ 1:0]  card_type,         // 0=UNKNOWN    , 1=SDv1    , 2=SDv2  , 3=SDHCv2
    output wire [1:0]   data_stat,
    output wire [31:0]  hs_status_o,
    // user read sector command interface (sync with clk)
    input  wire         rstart,           //读开始信号
    input  wire [31:0]  rsector,          //读起始扇区  
    input  wire [7:0]   rsector_count,    //读扇区数量
    output wire         rbusy,           //初始化未完成
    output wire         wait_to_read,           //可以读的状态
    output wire          rsector_done,     //一个扇区读取完毕
    // sector data output interface (sync with clk)
    output reg          outen,             // when outen=1, a byte of sector content is read out from outbyte
    output reg  [ 8:0]  outaddr,           // outaddr from 0 to 511, because the sector size is 512
    output reg  [ 7:0]  outbyte            // a byte of sector content
) /* synthesis syn_hier = "hard" */;

localparam [1:0] UNKNOWN = 2'd0,      // SD card type
                 SDv1    = 2'd1,
                 SDv2    = 2'd2,
                 SDHCv2  = 2'd3;


localparam integer SLOWCLKDIV_INT = (CLK_FREQ_HZ / (2 * 86_000)) - 1;
localparam [15:0] SLOWCLKDIV = (SLOWCLKDIV_INT < 1) ? 16'd1 : SLOWCLKDIV_INT[15:0];
// ceil() keeps the generated clock at or below the requested frequency.
// CHECK and SWITCH run at the original 6.25 MHz preparation clock.
localparam integer DEFAULT_CLKDIV_INT = (CLK_FREQ_HZ + 12_500_000 - 1) / 12_500_000 - 1;
localparam integer HIGHCLKDIV_INT = (CLK_FREQ_HZ + 2 * SD_DATA_CLK_HZ - 1) / (2 * SD_DATA_CLK_HZ) - 1;
localparam [15:0] DEFAULT_CLKDIV = (DEFAULT_CLKDIV_INT < 1) ? 16'd1 : DEFAULT_CLKDIV_INT[15:0];
localparam [15:0] HIGH_CLKDIV = (HIGHCLKDIV_INT < 1) ? 16'd1 : HIGHCLKDIV_INT[15:0];

reg        start  = 1'b0;
reg [15:0] precnt = 0;
reg [ 5:0] cmd    = 0;
reg [31:0] arg    = 0;
reg [15:0] clkdiv = SLOWCLKDIV;



wire       busy, done, timeout, syntaxe;
wire[31:0] resparg;

// Completion pulse for the 17-clock data-tail interval.  Keep this explicit
// declaration so the module also compiles with `default_nettype none` enabled.
wire       asyn_done;

reg        sdv1_maybe = 1'b0;
reg [ 2:0] cmd8_cnt   = 0;
reg [15:0] rca = 0;
// RWAIT stops after1000001; its final increment reaches1000002.
reg [19:0] ridx   = 0;

localparam [3:0] CMD0      = 4'd0,            
                 CMD8      = 4'd1,
                 CMD55_41  = 4'd2,
                 ACMD41    = 4'd3,
                 CMD2      = 4'd4,
                 CMD3      = 4'd5,
                 CMD7      = 4'd6,
                 CMD55_6   = 4'd7,
                 ACMD6     = 4'd8,
                 CMD6      = 4'd9,              //mode1
                 CMD16     = 4'd10,
                 WAIT      = 4'd11,             //传输态            官方定义
                 CMD17     = 4'd12,
                 CMD18     = 4'd13,
                 READING   = 4'd14,             //sending data state 官方定义
                 CMD12     = 4'd15;


reg [3:0] sdcmd_stat = CMD0;

reg        sdclkl = 1'b0;
localparam [1:0] RWAIT    = 2'd0,               //等待数据接受的状态，一旦四dat线拉低，进入接收状态，不处于sending data state那么就严格待在这个状态
                 RDURING  = 2'd1,               //接收状态，接收一个块的数据
                 RTAIL    = 2'd2,               //有效数据块后面存在CRC校验码，可加入校验，这里我选择不校验（若较真可以加上）
                 RTIMEOUT = 2'd3;               //超时状态，也就是说一定时间内SD卡并未在数据线上响应
reg [1:0] sddat_stat = RWAIT;
reg [7:0]counter_sector=0;

// CMD6 receives a 64-byte, four-bit data block independently of the R1
// command response. Only diagnostic fields are retained; every data bit
// participates in the four SD CRC16 accumulators (polynomial 0x1021).
reg [3:0] init_error_q;
reg hs_enabled_q, hs_phase_q, hs_command_started_q, hs_cmd_done_q;
reg hs_rx_start_q, hs_rx_done_q;
reg [3:0] hs_rx_error_q;
reg [15:0] hs_support_q, hs_busy_q;
reg [3:0] hs_selected_q;
reg [7:0] hs_version_q;
localparam [2:0] HS_IDLE=0, HS_START=1, HS_DATA=2, HS_CRC=3, HS_END=4;
localparam integer HS_TIMER_W = (HS_TIMEOUT_CYCLES < 2) ? 1 : $clog2(HS_TIMEOUT_CYCLES + 1);
reg [2:0] hs_rx_state_q;
reg [HS_TIMER_W-1:0] hs_timer_q;
// Track the timeout comparison at the existing timer register boundary.
// The counter wraps at HS_TIMER_W bits: explicitly exclude its all-one
// predecessor. TIMEOUT=1 has threshold0 and therefore every binary next
// count is expired. Other supported integer settings retain the original
// unsigned relational expression, including TIMEOUT=0 (never expired).
reg hs_timer_expired_q;
wire hs_timer_next_expired_w =
    ((HS_TIMEOUT_CYCLES == 1) ? 1'b1 :
     ((hs_timer_q >= HS_TIMEOUT_CYCLES-2) && !(&hs_timer_q))) ^
    // Addition of an X/Z counter makes the next counter/comparison X.
    // This ordinary four-state compatibility term is0 in binary hardware.
    ((^hs_timer_q) ^ (^hs_timer_q));
reg [6:0] hs_nibble_q;
reg [3:0] hs_crc_bit_q;
reg [15:0] hs_crc0_q, hs_crc1_q, hs_crc2_q, hs_crc3_q;
reg hs_crc_bad_q;
wire [3:0] sd_dat_pin = {sddat3, sddat2, sddat1, sddat0};
wire sd_io_rise_q;
wire sd_io_capture_early;
// Local negative-edge reset release: asynchronous assertion, two receiving
// edges before release. Only these explicit synchronizer async entries are
// excepted; their Q-to-leaf recovery/removal and all D paths remain timed.
(* PAP_ASYNC_REG = 1 *) reg sd_negrst_meta_q /* synthesis syn_preserve=1 */;
(* PAP_ASYNC_REG = 1 *) reg sd_negrst_sync_q /* synthesis syn_preserve=1 */;
always @(negedge clk or negedge rstn)
 if(!rstn) begin sd_negrst_meta_q<=1'b0;sd_negrst_sync_q<=1'b0;end
 else begin sd_negrst_meta_q<=1'b1;sd_negrst_sync_q<=sd_negrst_meta_q;end
wire sd_negrst_n=sd_negrst_sync_q;

reg sd_io_slow_q;
always @(negedge clk or negedge sd_negrst_n)
    if(!sd_negrst_n) sd_io_slow_q <= 1'b1;
    else sd_io_slow_q <= !hs_enabled_q;
// Direct pin-to-register connection permits input IOFF packing. At HS50,
// capture only once after the logical rise; keep that preceding SD bit held
// for the later core processing edge. Slow modes retain free-running capture.
(* syn_useioff = 1 *) reg [3:0] sd_dat_io_q;
wire sd_io_capture_ce = (SD_IO_RAW_NEGEDGE != 0) ?
    (sd_io_slow_q || sd_io_capture_early) : (!hs_enabled_q || sd_io_rise_q);
generate
if (SD_IO_RAW_NEGEDGE != 0) begin : g_dat_io_negedge
    always @(negedge clk or negedge sd_negrst_n)
        if (!sd_negrst_n) sd_dat_io_q <= 4'hf;
        else if (sd_io_capture_ce) sd_dat_io_q <= sd_dat_pin;
end else begin : g_dat_io_posedge
    always @(posedge clk or negedge rstn)
        if (!rstn) sd_dat_io_q <= 4'hf;
        else if (sd_io_capture_ce) sd_dat_io_q <= sd_dat_pin;
end
endgenerate
// Production RAW22.5 is held until the next SD period. This local
// negative-edge copy receives it at27.5, before the unchanged consume30.
// IOFF->copy is normally timed at5ns and copy->consumer at2.5ns; no new
// timing exception. Configurations without the required held-data phase
// retain the original direct path.
wire [3:0] sd_dat;
generate
if (SD_IO_PIPELINE && SD_IO_RAW_NEGEDGE && SD_IO_DATA_EXTRA_CYCLES >= 3) begin : g_dat_core_stage
    (* syn_preserve = 1 *) reg [3:0] sd_dat_core_q;
    always @(negedge clk or negedge sd_negrst_n)
        if (!sd_negrst_n) sd_dat_core_q <= 4'hf;
        else sd_dat_core_q <= sd_dat_io_q;
    assign sd_dat = sd_dat_core_q;
end else begin : g_dat_core_direct
    assign sd_dat = SD_IO_PIPELINE ? sd_dat_io_q : sd_dat_pin;
end
endgenerate
wire sd_fall_ce = sdclkl && !sdclk;
reg sd_fall_delayed_q;
always @(posedge clk or negedge rstn) begin
    if (!rstn) sd_fall_delayed_q <= 0;
    else sd_fall_delayed_q <= sd_fall_ce;
end
localparam integer SD_IO_DATA_PIPE_W = (SD_IO_DATA_EXTRA_CYCLES < 1) ? 1 : SD_IO_DATA_EXTRA_CYCLES;
reg [SD_IO_DATA_PIPE_W-1:0] sd_io_data_ce_q;
always @(posedge clk or negedge rstn) begin
    if (!rstn) sd_io_data_ce_q <= 0;
    else sd_io_data_ce_q <= (sd_io_data_ce_q << 1) | sd_fall_ce;
end
wire sd_io_data_ce = (SD_IO_DATA_EXTRA_CYCLES == 0) ? sd_fall_ce : sd_io_data_ce_q[SD_IO_DATA_PIPE_W-1];
wire sd_data_sample_ce = (SD_IO_PIPELINE && hs_enabled_q) ? sd_io_data_ce :
    ((SD_READ_PHASE_200_50 && hs_enabled_q) ? sd_fall_delayed_q : sd_fall_ce);

// HS_STATUS: error[3:0], enabled[4], switch-mode[5], R1-done[6],
// data-done[7], selected[11:8], status-version[19:12], supported[20],
// busy[21], receive-state[24:22]. Errors: 1 R1, 2 data timeout,
// 3 CRC16, 4 wrong selection, 5 unsupported, 6 busy, 7 end token,
// 8 unsupported status format. All failures require hardware reset.
assign hs_status_o = {7'd0, hs_rx_state_q, hs_busy_q[1], hs_support_q[1],
                      hs_version_q, hs_selected_q, hs_rx_done_q,
                      hs_cmd_done_q, hs_phase_q, hs_enabled_q, init_error_q};

function [15:0] sd_crc16_next;
    input [15:0] crc;
    input inbit;
    begin
        sd_crc16_next = {crc[14:0], 1'b0} ^ ((crc[15] ^ inbit) ? 16'h1021 : 16'h0000);
    end
endfunction

always @(posedge clk or negedge rstn) begin
    if (!rstn) begin
        hs_rx_state_q <= HS_IDLE;
        hs_timer_q <= 0;
        hs_timer_expired_q <= ({HS_TIMER_W{1'b0}} >= HS_TIMEOUT_CYCLES-1);
        hs_rx_done_q <= 0;
        hs_rx_error_q <= 0;
        hs_support_q <= 0;
        hs_busy_q <= 0;
        hs_selected_q <= 0;
        hs_version_q <= 0;
        hs_nibble_q <= 0;
        hs_crc_bit_q <= 0;
        hs_crc0_q <= 0; hs_crc1_q <= 0; hs_crc2_q <= 0; hs_crc3_q <= 0;
        hs_crc_bad_q <= 0;
    end else if (hs_rx_start_q) begin
        hs_rx_state_q <= HS_START;
        hs_timer_q <= 0;
        hs_timer_expired_q <= ({HS_TIMER_W{1'b0}} >= HS_TIMEOUT_CYCLES-1);
        hs_rx_done_q <= 0;
        hs_rx_error_q <= 0;
        hs_support_q <= 0;
        hs_busy_q <= 0;
        hs_selected_q <= 0;
        hs_version_q <= 0;
        hs_nibble_q <= 0;
        hs_crc_bit_q <= 0;
        hs_crc0_q <= 0; hs_crc1_q <= 0; hs_crc2_q <= 0; hs_crc3_q <= 0;
        hs_crc_bad_q <= 0;
    end else if (hs_rx_state_q != HS_IDLE) begin
        if (hs_timer_expired_q) begin
            hs_rx_state_q <= HS_IDLE;
            hs_rx_done_q <= 1;
            hs_rx_error_q <= 4'd2;
        end else begin
            hs_timer_q <= hs_timer_q + 1'b1;
            hs_timer_expired_q <= hs_timer_next_expired_w;
            if (sd_fall_ce) begin
                case (hs_rx_state_q)
                    HS_START: if (sd_dat == 0) begin
                        hs_rx_state_q <= HS_DATA;
                        // hs_rx_start_q already cleared this counter before HS_START.
                    end
                    HS_DATA: begin
                        hs_crc0_q <= sd_crc16_next(hs_crc0_q, sd_dat[0]);
                        hs_crc1_q <= sd_crc16_next(hs_crc1_q, sd_dat[1]);
                        hs_crc2_q <= sd_crc16_next(hs_crc2_q, sd_dat[2]);
                        hs_crc3_q <= sd_crc16_next(hs_crc3_q, sd_dat[3]);
                        // SDA switch status: group-1 support[415:400],
                        // selected[379:376], version[375:368], busy[287:272].
                        case (hs_nibble_q)
                            24: hs_support_q[15:12] <= sd_dat;
                            25: hs_support_q[11:8] <= sd_dat;
                            26: hs_support_q[7:4] <= sd_dat;
                            27: hs_support_q[3:0] <= sd_dat;
                            33: hs_selected_q <= sd_dat;
                            34: hs_version_q[7:4] <= sd_dat;
                            35: hs_version_q[3:0] <= sd_dat;
                            56: hs_busy_q[15:12] <= sd_dat;
                            57: hs_busy_q[11:8] <= sd_dat;
                            58: hs_busy_q[7:4] <= sd_dat;
                            59: hs_busy_q[3:0] <= sd_dat;
                            default: begin end
                        endcase
                        if (hs_nibble_q == 127) begin
                            hs_rx_state_q <= HS_CRC;
                            hs_crc_bit_q <= 0;
                        end else
                            hs_nibble_q <= hs_nibble_q + 1'b1;
                    end
                    HS_CRC: begin
                        if (sd_dat != {hs_crc3_q[15], hs_crc2_q[15], hs_crc1_q[15], hs_crc0_q[15]})
                            hs_crc_bad_q <= 1;
                        hs_crc0_q <= {hs_crc0_q[14:0],1'b0};
                        hs_crc1_q <= {hs_crc1_q[14:0],1'b0};
                        hs_crc2_q <= {hs_crc2_q[14:0],1'b0};
                        hs_crc3_q <= {hs_crc3_q[14:0],1'b0};
                        if (hs_crc_bit_q == 15)
                            hs_rx_state_q <= HS_END;
                        else
                            hs_crc_bit_q <= hs_crc_bit_q + 1'b1;
                    end
                    HS_END: begin
                        hs_rx_state_q <= HS_IDLE;
                        hs_rx_done_q <= 1;
                        if (hs_crc_bad_q)
                            hs_rx_error_q <= 4'd3;
                        else if (sd_dat != 4'hf)
                            hs_rx_error_q <= 4'd7;
                    end
                    default: hs_rx_state_q <= HS_IDLE;
                endcase
            end
        end
    end
end
//标记点，数据接收计数以及返回初始化完成和读操作完成标准信号
//
assign rbusy=(sdcmd_stat<=9) && (init_error_q == 0);
assign wait_to_read=sdcmd_stat==WAIT;


assign card_stat = sdcmd_stat;    //卡状态即cmd状态
assign data_stat=sddat_stat;

//发送命令的子模块
sdcmd_ctrl #(.SD_IO_PIPELINE(SD_IO_PIPELINE), .SD_IO_RAW_NEGEDGE(SD_IO_RAW_NEGEDGE),
    .SD_IO_CMD_EXTRA_CYCLES(SD_IO_CMD_EXTRA_CYCLES)) u_sdcmd_ctrl (
    .rstn        ( rstn         ),
    .clk         ( clk          ),
    .sdclk       ( sdclk        ),
    .sd_io_rise_q_o ( sd_io_rise_q ),
    .sd_io_capture_early_o ( sd_io_capture_early ),
    .sdcmd       ( sdcmd        ),
    .clkdiv      ( clkdiv       ),
    .start       ( start        ),
    .precnt      ( precnt       ),
    .cmd         ( cmd          ),
    .arg         ( arg          ),
    .busy        ( busy         ),
    .done        ( done         ),
    .timeout     ( timeout      ),
    .syntaxe     ( syntaxe      ),
    .resparg     ( resparg      )
);

task set_cmd;
    input [ 0:0] _start;
    input [15:0] _precnt;
    input [ 5:0] _cmd;
    input [31:0] _arg;
//task automatic set_cmd(input _start, input[15:0] _precnt='0, input[5:0] _cmd='0, input[31:0] _arg='0 );
begin
    start  <= _start;
    precnt <= _precnt;
    cmd    <= _cmd;
    arg    <= _arg;
end
endtask

always @ (posedge clk or negedge rstn)
    if(~rstn) begin
        set_cmd(0,0,0,0);
        clkdiv      <= SLOWCLKDIV;
        rca         <= 0;
        sdv1_maybe  <= 1'b0;
        card_type   <= UNKNOWN;
        sdcmd_stat  <= CMD0;
        cmd8_cnt    <= 0;
        init_error_q <= 0;
        hs_enabled_q <= 0;
        hs_phase_q <= 0;
        hs_command_started_q <= 0;
        hs_cmd_done_q <= 0;
        hs_rx_start_q <= 0;
    end else begin
        set_cmd(0,0,0,0);
        hs_rx_start_q <= 0;
        if (sdcmd_stat == CMD6) begin
            // CMD and DAT can complete in either order. Arm DAT before the
            // command starts and never reissue while its status is draining.
            if (init_error_q != 0) begin
                // Sticky failure is visible through HS_STATUS and ERROR.
                // Hardware reset restarts card initialization.
            end else if (!hs_command_started_q && !busy) begin
                set_cmd(1, 256, 6, hs_phase_q ? 32'h80fffff1 : 32'h00fffff1);
                hs_command_started_q <= 1;
                hs_cmd_done_q <= 0;
                hs_rx_start_q <= 1;
            end else if (done && hs_command_started_q) begin
                if (timeout || syntaxe || (|resparg[31:19]) || resparg[16] || resparg[7])
                    init_error_q <= 4'd1;
                else
                    hs_cmd_done_q <= 1;
            end else if (hs_cmd_done_q && hs_rx_done_q) begin
                if (hs_rx_error_q != 0)
                    init_error_q <= hs_rx_error_q;
                else if (!hs_support_q[1])
                    init_error_q <= 4'd5;
                else if (hs_version_q > 1)
                    init_error_q <= 4'd8;
                // Version 0 does not define the busy fields (SDA table 4-13).
                else if ((hs_version_q == 1) && hs_busy_q[1])
                    init_error_q <= 4'd6;
                else if (!hs_phase_q) begin
                    hs_phase_q <= 1;
                    hs_command_started_q <= 0;
                    hs_cmd_done_q <= 0;
                end else if (hs_selected_q != 1)
                    init_error_q <= 4'd4;
                else begin
                    clkdiv <= HIGH_CLKDIV;
                    hs_enabled_q <= 1;
                    sdcmd_stat <= CMD16;
                end
            end
        end else if(sdcmd_stat == READING) begin
            if(sddat_stat==RTIMEOUT) begin
                if(rsector_count==1)
                sdcmd_stat <= CMD17;
                else if(rsector_count>=2)
                sdcmd_stat <= CMD18;
            end 
            else if((counter_sector==rsector_count-1)&&rsector_done&&rsector_count==1)       //扇区
                    sdcmd_stat <= WAIT;
            else if(counter_sector==rsector_count-1&&rsector_done)  
                    sdcmd_stat <= CMD12;               
        end 
        else if(sdcmd_stat==WAIT)
        begin
          if(rstart&&rsector_count==1) 
             sdcmd_stat <= CMD17;  
           else if(rstart&&rsector_count>=2)
            sdcmd_stat <= CMD18; 
        end
               
        else if(~busy) begin
            case(sdcmd_stat)
                CMD0    :   set_cmd(1, INIT_PRECLOCKS, 0, 'h00000000);
                CMD8    :   set_cmd(1,                 512 ,  8,  'h000001aa);
                CMD55_41:   set_cmd(1,                 512 , 55,  'h00000000);
                ACMD41  :   set_cmd(1,                 256 , 41,  'h40100000);
                CMD2    :   set_cmd(1,                 256 ,  2,  'h00000000);
                CMD3    :   set_cmd(1,                 256 ,  3,  'h00000000);
                CMD7    :   set_cmd(1,                 256 ,  7, {rca,16'h0});
                CMD55_6 :   set_cmd(1,                 512 , 55, {rca,16'h0});
                ACMD6   :   set_cmd(1,                 256 ,  6,  'h00000002);
                CMD16   :   set_cmd(1, 512, 16,  'h00000200);
                CMD17   :   set_cmd(1, 96, 17, (card_type==SDHCv2) ? rsector : (rsector<<9) );
                CMD18   :   set_cmd(1, 96, 18, (card_type==SDHCv2) ? rsector : (rsector<<9) );
                CMD12   :   set_cmd(1, 96, 12, 'h00000000);        
            endcase
        end else if(done) begin
            case(sdcmd_stat)
                CMD0    :   sdcmd_stat <= CMD8;
                CMD8    :   if(~timeout && ~syntaxe && resparg[7:0]==8'haa) begin
                                sdcmd_stat <= CMD55_41;
                            end else if(timeout) begin
                                cmd8_cnt <= cmd8_cnt + 3'd1;
                                if (cmd8_cnt == 3'b111) begin
                                    sdv1_maybe <= 1'b1;
                                    sdcmd_stat <= CMD55_41;
                                end
                            end
                CMD55_41:   if(~timeout && ~syntaxe)
                                sdcmd_stat <= ACMD41;
                ACMD41  :   if(~timeout && ~syntaxe && resparg[31]) begin
                                card_type <= sdv1_maybe ? SDv1 : (resparg[30] ? SDHCv2 : SDv2);
                                sdcmd_stat <= CMD2;
                            end else begin
                                sdcmd_stat <= CMD55_41;
                            end
                CMD2    :   if(~timeout && ~syntaxe)
                                sdcmd_stat <= CMD3;
                CMD3    :   if(~timeout && ~syntaxe) begin
                                rca <= resparg[31:16];
                                sdcmd_stat <= CMD7;
                            end
                CMD7    :   if(~timeout && ~syntaxe) begin
                                clkdiv  <= DEFAULT_CLKDIV;
                                sdcmd_stat <=CMD55_6;
                            end
                CMD55_6 :   if(~timeout && ~syntaxe)
                                sdcmd_stat <= ACMD6;  
                ACMD6   :   if(~timeout && ~syntaxe)
                                sdcmd_stat <= CMD6;  
                CMD16   :   if(~timeout && ~syntaxe)
                                sdcmd_stat <= WAIT;                    
                CMD17   :   if(~timeout && ~syntaxe)
                                sdcmd_stat <= READING;                       
                CMD18   :   if(~timeout && ~syntaxe)
                                sdcmd_stat <= READING;   
                CMD12   :   if(~timeout && ~syntaxe)
                                sdcmd_stat <= WAIT;                
            endcase
        end
    end

// Capture sampled nibble and event together before receive-state logic.
reg [3:0] rx_sample_data_q;
reg rx_sample_valid_q;
always @(posedge clk or negedge rstn) begin
    if (!rstn) begin
        rx_sample_data_q <= 4'hf;
        rx_sample_valid_q <= 1'b0;
    end else begin
        rx_sample_valid_q <= (sdcmd_stat == READING) && sd_data_sample_ce;
        if (sd_data_sample_ce) rx_sample_data_q <= sd_dat;
    end
end

always @ (posedge clk or negedge rstn)
    if(~rstn) begin
        outen   <= 1'b0;
        outaddr <= 0;
        sdclkl  <= 1'b0;
        sddat_stat <= RWAIT;
        ridx    <= 0;
    end else begin
        outen   <= 1'b0;
        outaddr <= 0;
        sdclkl  <= sdclk;
        if(sdcmd_stat!=READING) begin
            sddat_stat <= RWAIT;
            ridx   <= 0;
        end else if(rx_sample_valid_q) begin
            case(sddat_stat)
                RWAIT   : begin
                    if(rx_sample_data_q == 4'h0) begin
                        sddat_stat <= RDURING;
                        ridx   <= 0;
                    end else begin
                        if(ridx > 1000000)      // according to SD datasheet, 1ms is enough to wait for DAT result, here, we set timeout to 1000000 clock cycles = 80ms (when SDCLK=12.5MHz)
                            sddat_stat <= RTIMEOUT;
                        ridx   <= ridx + 1;
                    end
                end
                RDURING : begin
                    outbyte[3'd7 - 4*ridx[0]] <= rx_sample_data_q[3];
                    outbyte[3'd6 - 4*ridx[0]] <= rx_sample_data_q[2];
                    outbyte[3'd5 - 4*ridx[0]] <= rx_sample_data_q[1];
                    outbyte[3'd4 - 4*ridx[0]] <= rx_sample_data_q[0];
                    if(ridx[0] == 1'd1) begin
                        outen  <= 1'b1;
                        outaddr<= ridx[9:1];
                    end
                    if(ridx >= 512*2-1) begin
                        sddat_stat <= RTAIL;
                        ridx   <= 0; 
                    end else begin
                        ridx   <= ridx + 1;
                    end
                end
                RTAIL   : begin
                    ridx   <= ridx + 1;
                    if (ridx >= 17-1)
                        begin
                        sddat_stat <= RWAIT; 
                        ridx<=0;
                        end                   
                end
            endcase
        end
    end


assign asyn_done=(sddat_stat==RTAIL&&ridx==17-1);

reg asyn_done1;
always@(posedge clk)
asyn_done1<=asyn_done;

assign rsector_done=!asyn_done1&&asyn_done;

always@(posedge clk or negedge rstn)
if(~rstn) 
counter_sector<=0;
else if(sdcmd_stat==READING)
begin
if((counter_sector==rsector_count-1)&&rsector_done)
counter_sector<=0;
else if(rsector_done)
counter_sector<=counter_sector+1;
end
else counter_sector<=0;



endmodule

