// Passive ingress monitor. It never gates or delays the parser's byte stream.
// Input includes preamble/SFD and FCS. CRC is reflected Ethernet CRC-32,
// initialized to all ones; a complete frame including FCS has DEBB20E3 residue.
`timescale 1ns/1ps
module gmii_fcs_monitor (
    input wire clk, rst_n,
    input wire [7:0] data,
    input wire valid, error,
    output reg [31:0] good_count,
    output reg [31:0] bad_count,
    output reg [31:0] malformed_count,
    // Combinational decision for the first valid-low (EOF) edge. A packet
    // store samples it on that edge, BEFORE the CRC registers clear.
    output wire packet_good
);
    reg active, sfd, had_error;
    reg [3:0] preamble;
    reg [15:0] length;
    reg [31:0] crc;
    assign packet_good = active && sfd && !had_error && length >= 64 &&
                         crc == 32'hDEBB20E3;
    function [31:0] next_crc;
        input [31:0] c;
        input [7:0] d;
        reg [31:0] t;
        integer i;
        begin
            t = c ^ {24'd0,d};
            for(i=0;i<8;i=i+1)
                t = t[0] ? ((t >> 1) ^ 32'hEDB88320) : (t >> 1);
            next_crc = t;
        end
    endfunction
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            active<=0; sfd<=0; had_error<=0; preamble<=0;
            length<=0; crc<=32'hFFFFFFFF;
            good_count<=0; bad_count<=0; malformed_count<=0;
        end else if (!valid) begin
            if (active) begin
                if (!sfd || length<64) malformed_count<=malformed_count+1'b1;
                else if (had_error || crc!=32'hDEBB20E3) bad_count<=bad_count+1'b1;
                else good_count<=good_count+1'b1;
            end
            active<=0; sfd<=0; had_error<=0; preamble<=0;
            length<=0; crc<=32'hFFFFFFFF;
        end else begin
            active<=1;
            had_error<=had_error | error;
            if (!sfd) begin
                if (data==8'h55) begin
                    if (preamble<7) preamble<=preamble+1'b1;
                end else if (data==8'hD5 && preamble>=7) begin
                    sfd<=1;
                end else preamble<=0;
            end else begin
                crc<=next_crc(crc,data);
                if (length!=16'hFFFF) length<=length+1'b1;
            end
        end
    end
endmodule
