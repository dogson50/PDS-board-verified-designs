// Same-clock complete-packet CRC gate. A32-slot ring tolerates short packets
// following a long packet while fill/replay stay parallel, one byte/clock.
// Input includes preamble/SFD/FCS. packet_good is sampled at first valid-low
// before the external (original, still visible) post-slot CRC monitor clears.
// No unverified prefix reaches the UDP parser. Not ECC or error masking.
`timescale 1ns/1ps
module gmii_mac_packet_filter #(
    parameter integer BYTE_ADDR_WIDTH=11,
    parameter integer SLOT_ADDR_WIDTH=5,
    parameter integer FRAME_ADMISSION_FENCE=0,
    // Internal GMII bus only, not a physical IEEE inter-frame gap setting.
    parameter integer INTER_PACKET_GAP=4
)(
    input wire clk,rst_n,
    input wire [7:0] data_in,
    input wire valid_in,error_in,packet_good,
    input wire frame_ready,
    output wire packet0_pending,
    output reg [7:0] data_out,
    output reg valid_out,error_out,
    output reg [31:0] filtered_packets,storage_drops,
    output wire [31:0] status
);
    localparam integer SLOT_BYTES=1<<BYTE_ADDR_WIDTH;
    localparam integer SLOTS=1<<SLOT_ADDR_WIDTH;
    localparam integer PTR_WIDTH=SLOT_ADDR_WIDTH+1;
    localparam [2:0] IDLE=0,FETCH=1,STREAM=2,GAP=3,WAIT_FRAME=4;
    reg [7:0] packet_ram [0:SLOTS*SLOT_BYTES-1] /* synthesis syn_ramstyle="block_ram" */;
    // Same-clock stable descriptors. No asynchronous LUT-RAM crossing.
    reg [BYTE_ADDR_WIDTH+2:0] descriptors [0:SLOTS-1];
    wire local_rst_n;
    rst_sync #(.STAGES(3)) u_reset(.clk(clk),.rst_n_in(rst_n),.rst_n_out(local_rst_n));
    reg [PTR_WIDTH-1:0] wptr,rptr;
    wire full=wptr=={~rptr[PTR_WIDTH-1],rptr[PTR_WIDTH-2:0]};
    wire empty=wptr==rptr;
    reg was_valid,allocated,oversized,had_error,overrun,descriptor_fault;
    reg [BYTE_ADDR_WIDTH:0] byte_count;
    wire sop=valid_in && !was_valid;
    wire eof=was_valid && !valid_in;
    wire wr_byte=local_rst_n && valid_in && (sop ? !full : (allocated && byte_count<SLOT_BYTES));
    wire [BYTE_ADDR_WIDTH-1:0] wa=sop ? 0 : byte_count[BYTE_ADDR_WIDTH-1:0];
    wire publish=local_rst_n && eof && allocated;
    wire good=packet_good && !oversized && !had_error && byte_count!=0;
    reg [2:0] state;
    reg [BYTE_ADDR_WIDTH+2:0] descriptor_q;
    reg packet0_candidate;
    reg [BYTE_ADDR_WIDTH:0] packet_length,issue_index;
    reg [7:0] ram_q;
    reg read_pending,read_last;
    reg [7:0] gap_remaining;
    reg [15:0] replayed_packets;
    wire rd_byte=local_rst_n && state==STREAM && issue_index<packet_length;

    // Reset-free dual-port RAM operations, same independent read/write clock.
    always @(posedge clk) begin
        if(wr_byte)packet_ram[{wptr[SLOT_ADDR_WIDTH-1:0],wa}]<=data_in;
        if(publish)descriptors[wptr[SLOT_ADDR_WIDTH-1:0]]<=
            {packet0_candidate && byte_count>=70,good,byte_count};
        if(local_rst_n && state==IDLE && !empty)descriptor_q<=descriptors[rptr[SLOT_ADDR_WIDTH-1:0]];
        if(rd_byte)ram_q<=packet_ram[{rptr[SLOT_ADDR_WIDTH-1:0],issue_index[BYTE_ADDR_WIDTH-1:0]}];
    end
    always @(posedge clk or negedge local_rst_n) begin
        if(!local_rst_n)begin
            wptr<=0;rptr<=0;was_valid<=0;allocated<=0;oversized<=0;had_error<=0;
            byte_count<=0;overrun<=0;descriptor_fault<=0;state<=IDLE;
            packet_length<=0;issue_index<=0;read_pending<=0;read_last<=0;gap_remaining<=0;
            replayed_packets<=0;data_out<=0;valid_out<=0;error_out<=0;packet0_candidate<=0;
            filtered_packets<=0;storage_drops<=0;
        end else begin
            was_valid<=valid_in;
            // Classify fixed native IPv4/UDP CAM0 packet0 while filling.
            // This is ONLY a fence tag, not a replacement for CRC or parser
            // header/IP/geometry validation. Bad descriptors never wait.
            if(sop)packet0_candidate<=data_in==8'h55;
            else if(valid_in)case(wa)
                7:  packet0_candidate<=packet0_candidate && data_in==8'hd5;
                20: packet0_candidate<=packet0_candidate && data_in==8'h08;
                21: packet0_candidate<=packet0_candidate && data_in==0;
                22: packet0_candidate<=packet0_candidate && data_in==8'h45;
                31: packet0_candidate<=packet0_candidate && data_in==17;
                44: packet0_candidate<=packet0_candidate && data_in==8'h13;
                45: packet0_candidate<=packet0_candidate && data_in==8'h88;
                50: packet0_candidate<=packet0_candidate && data_in=="C";
                51: packet0_candidate<=packet0_candidate && data_in=="A";
                52: packet0_candidate<=packet0_candidate && data_in=="M";
                53: packet0_candidate<=packet0_candidate && data_in=="0";
                58,59:packet0_candidate<=packet0_candidate && data_in==0;
                default:;
            endcase
            if(sop)begin allocated<=!full;oversized<=0;had_error<=error_in;byte_count<=1;end
            else if(valid_in)begin
                had_error<=had_error | error_in;
                if(byte_count<SLOT_BYTES)byte_count<=byte_count+1'b1;else oversized<=1;
            end else if(eof)begin
                allocated<=0;byte_count<=0;
                if(!allocated || oversized)begin overrun<=1;storage_drops<=storage_drops+1'b1;end
                if(allocated)wptr<=wptr+1'b1;
            end
            read_pending<=rd_byte;read_last<=rd_byte && issue_index+1'b1==packet_length;
            valid_out<=read_pending;error_out<=0;
            if(read_pending)data_out<=ram_q;
            case(state)
                IDLE:if(!empty)state<=FETCH;
                FETCH:begin
                    issue_index<=0;packet_length<=descriptor_q[BYTE_ADDR_WIDTH:0];
                    if(!descriptor_q[BYTE_ADDR_WIDTH+1] || descriptor_q[BYTE_ADDR_WIDTH:0]==0 ||
                       descriptor_q[BYTE_ADDR_WIDTH:0]>SLOT_BYTES)begin
                        if(descriptor_q[BYTE_ADDR_WIDTH+1])descriptor_fault<=1;
                        filtered_packets<=filtered_packets+1'b1;rptr<=rptr+1'b1;state<=IDLE;
                    end else if(FRAME_ADMISSION_FENCE != 0 && descriptor_q[BYTE_ADDR_WIDTH+2] && !frame_ready)
                        state<=WAIT_FRAME;
                    else state<=STREAM;
                end
                WAIT_FRAME:if(frame_ready)state<=STREAM;
                STREAM:begin
                    if(rd_byte)issue_index<=issue_index+1'b1;
                    if(read_pending && read_last)begin
                        replayed_packets<=replayed_packets+1'b1;rptr<=rptr+1'b1;
                        gap_remaining<=INTER_PACKET_GAP;state<=GAP;
                    end
                end
                GAP:if(gap_remaining==0)state<=IDLE;else gap_remaining<=gap_remaining-1'b1;
                default:begin descriptor_fault<=1;state<=IDLE;end
            endcase
        end
    end
    // Nonhalting witnesses, never a mask of original raw/post-slot FCS counts.
    assign packet0_pending = FRAME_ADMISSION_FENCE != 0 && state==WAIT_FRAME;
    assign status={overrun,descriptor_fault,(state==STREAM),12'd0,packet0_pending,replayed_packets};
endmodule
