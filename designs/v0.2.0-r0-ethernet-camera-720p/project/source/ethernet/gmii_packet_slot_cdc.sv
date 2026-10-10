// Packet-atomic RX -> MAC CDC. Each slot's bytes/descriptor are immutable
// from the RX EOF commit until the MAC releases its ownership pointer.
// No independently advancing byte/decision FIFOs, speculative empty reads,
// or permanent overflow quarantine. This cannot repair a bad raw RX FCS.
`timescale 1ns/1ps
module gmii_packet_slot_cdc #(
    parameter integer SLOT_ADDR_WIDTH = 5,
    parameter integer BYTE_ADDR_WIDTH = 11,
    parameter integer INTER_PACKET_GAP = 12
)(
    input wire rst_n, rx_clk, mac_clk,
    input wire [7:0] rx_data,
    input wire rx_valid, rx_error, rx_packet_good,
    output reg [7:0] mac_data,
    output reg mac_valid, mac_error,
    output reg [31:0] filtered_packets,
    output wire [31:0] status,
    output reg [31:0] storage_drop_count
);
    localparam integer SLOTS = 1 << SLOT_ADDR_WIDTH;
    localparam integer SLOT_BYTES = 1 << BYTE_ADDR_WIDTH;
    localparam integer PTR_WIDTH = SLOT_ADDR_WIDTH + 1;
    localparam [2:0] IDLE=0, FETCH=1, STREAM=2, GAP=3;
    // An Ethernet byte is committed with its original preamble/SFD/FCS.
    (* ram_style="block" *) reg [7:0] packet_ram [0:SLOTS*SLOT_BYTES-1];
    // ADS UG990102 section8.2.18 documents syn_ramstyle="block_ram".
    // Generic ram_style="block" did not force this tiny array to block RAM.
    reg [BYTE_ADDR_WIDTH+1:0] descriptor_ram [0:SLOTS-1]
        /* synthesis syn_ramstyle="block_ram" */;

    wire rx_rst_n, mac_rst_n;
    rst_sync #(.STAGES(3)) u_rx_reset (.clk(rx_clk), .rst_n_in(rst_n), .rst_n_out(rx_rst_n));
    rst_sync #(.STAGES(3)) u_mac_reset (.clk(mac_clk), .rst_n_in(rst_n), .rst_n_out(mac_rst_n));
    reg [PTR_WIDTH-1:0] wptr_bin, wptr_gray, rptr_bin, rptr_gray;
    (* ASYNC_REG="TRUE" *) reg [PTR_WIDTH-1:0] rptr_gray_wsync1, rptr_gray_wsync2;
    (* ASYNC_REG="TRUE" *) reg [PTR_WIDTH-1:0] wptr_gray_rsync1, wptr_gray_rsync2;
    wire [PTR_WIDTH-1:0] wptr_next = wptr_bin + 1'b1;
    wire [PTR_WIDTH-1:0] rptr_next = rptr_bin + 1'b1;
    wire full = wptr_gray == {~rptr_gray_wsync2[PTR_WIDTH-1:PTR_WIDTH-2],
                              rptr_gray_wsync2[PTR_WIDTH-3:0]};
    wire empty = rptr_gray == wptr_gray_rsync2;
    reg was_valid, allocated, oversized, had_error, storage_overrun;
    reg [BYTE_ADDR_WIDTH:0] byte_count;
    wire start_packet = rx_valid && !was_valid;
    wire end_packet = was_valid && !rx_valid;
    wire wr_byte = rx_rst_n && rx_valid &&
                   (start_packet ? !full : (allocated && byte_count < SLOT_BYTES));
    wire [BYTE_ADDR_WIDTH-1:0] wr_byte_address = start_packet ? 0 : byte_count[BYTE_ADDR_WIDTH-1:0];
    wire publish = rx_rst_n && end_packet && allocated;
    wire publish_good = rx_packet_good && !oversized && !had_error && byte_count != 0;

    // Keep RAM processes reset-free for genuine synchronous dual-port BRAM.
    always @(posedge rx_clk) begin
        if(wr_byte)
            packet_ram[{wptr_bin[SLOT_ADDR_WIDTH-1:0],wr_byte_address}] <= rx_data;
        if(publish)
            descriptor_ram[wptr_bin[SLOT_ADDR_WIDTH-1:0]] <= {publish_good,byte_count};
    end
    always @(posedge rx_clk or negedge rx_rst_n) begin
        if(!rx_rst_n) begin
            wptr_bin<=0; wptr_gray<=0; rptr_gray_wsync1<=0; rptr_gray_wsync2<=0;
            was_valid<=0; allocated<=0; oversized<=0; had_error<=0; byte_count<=0;
            storage_overrun<=0; storage_drop_count<=0;
        end else begin
            rptr_gray_wsync1<=rptr_gray; rptr_gray_wsync2<=rptr_gray_wsync1;
            was_valid<=rx_valid;
            if(start_packet) begin
                allocated<=!full; oversized<=0; had_error<=rx_error; byte_count<=1;
            end else if(rx_valid) begin
                had_error<=had_error | rx_error;
                if(byte_count<SLOT_BYTES) byte_count<=byte_count+1'b1;
                else oversized<=1;
            end else if(end_packet) begin
                allocated<=0; byte_count<=0;
                if(!allocated || oversized) begin
                    storage_overrun<=1; storage_drop_count<=storage_drop_count+1'b1;
                end
                if(allocated) begin
                    wptr_bin<=wptr_next; wptr_gray<=(wptr_next>>1)^wptr_next;
                end
            end
        end
    end

    reg [2:0] state;
    reg [15:0] packets_read;
    reg [7:0] gap_remaining;
    reg [BYTE_ADDR_WIDTH+1:0] descriptor_q;
    reg [BYTE_ADDR_WIDTH:0] packet_length, issue_index;
    reg [7:0] ram_q;
    reg read_pending, read_pending_last, descriptor_fault;
    (* ASYNC_REG="TRUE" *) reg [1:0] overrun_sync;
    wire rd_byte = mac_rst_n && state==STREAM && issue_index<packet_length;
    always @(posedge mac_clk) begin
        if(mac_rst_n && state==IDLE && !empty)
            descriptor_q <= descriptor_ram[rptr_bin[SLOT_ADDR_WIDTH-1:0]];
        if(rd_byte)
            ram_q <= packet_ram[{rptr_bin[SLOT_ADDR_WIDTH-1:0],issue_index[BYTE_ADDR_WIDTH-1:0]}];
    end

    always @(posedge mac_clk or negedge mac_rst_n) begin
        if(!mac_rst_n) begin
            rptr_bin<=0; rptr_gray<=0; wptr_gray_rsync1<=0; wptr_gray_rsync2<=0;
            state<=IDLE; packets_read<=0; gap_remaining<=0; packet_length<=0; issue_index<=0;
            read_pending<=0; read_pending_last<=0; descriptor_fault<=0; overrun_sync<=0;
            mac_data<=0; mac_valid<=0; mac_error<=0; filtered_packets<=0;
        end else begin
            wptr_gray_rsync1<=wptr_gray; wptr_gray_rsync2<=wptr_gray_rsync1;
            overrun_sync<={overrun_sync[0],storage_overrun};
            read_pending<=rd_byte;
            read_pending_last<=rd_byte && issue_index+1'b1==packet_length;
            mac_valid<=read_pending; mac_error<=0;
            if(read_pending) mac_data<=ram_q;
            case(state)
                IDLE: if(!empty) state<=FETCH;
                FETCH: begin
                    issue_index<=0;
                    packet_length<=descriptor_q[BYTE_ADDR_WIDTH:0];
                    if(!descriptor_q[BYTE_ADDR_WIDTH+1] ||
                       descriptor_q[BYTE_ADDR_WIDTH:0]==0 ||
                       descriptor_q[BYTE_ADDR_WIDTH:0]>SLOT_BYTES) begin
                        if(descriptor_q[BYTE_ADDR_WIDTH+1]) descriptor_fault<=1;
                        filtered_packets<=filtered_packets+1'b1;
                        packets_read<=packets_read+1'b1;
                        rptr_bin<=rptr_next; rptr_gray<=(rptr_next>>1)^rptr_next;
                        state<=IDLE;
                    end else state<=STREAM;
                end
                STREAM: begin
                    if(rd_byte) issue_index<=issue_index+1'b1;
                    if(read_pending && read_pending_last) begin
                        packets_read<=packets_read+1'b1;
                        // Release only after the final synchronous RAM byte
                        // is in the output register; no later RAM requests.
                        rptr_bin<=rptr_next; rptr_gray<=(rptr_next>>1)^rptr_next;
                        gap_remaining<=INTER_PACKET_GAP; state<=GAP;
                    end
                end
                GAP: if(gap_remaining==0) state<=IDLE;
                     else gap_remaining<=gap_remaining-1'b1;
                default: begin descriptor_fault<=1; state<=IDLE; end
            endcase
        end
    end
    // Faults are retained for acceptance; they DO NOT halt either endpoint.
    assign status={overrun_sync[1],descriptor_fault,(state==STREAM),13'd0,packets_read};
endmodule
