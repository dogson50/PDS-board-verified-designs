//------------------------------------------------------------------------------
// rtl8211f_mdio_init.v
//
// Receive-side RTL8211F management for the Ethernet RX-only design.
// It does not generate Ethernet packets or an RGMII TX data path. Its purpose
// is to select and verify the PHY RX delay mode required by pgl_rgmii_rx.
// The MDIO pins remain because removing PHY management would make a cold boot
// depend on an unverified strap or stale PHY register state.
//------------------------------------------------------------------------------
`timescale 1ns / 1ps

module mdio_clause22_master #(
    parameter integer MDC_DIV = 25
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        start,
    input  wire        write_cmd,
    input  wire [4:0]  phy_addr_cmd,
    input  wire [4:0]  reg_addr_cmd,
    input  wire [15:0] write_data_cmd,
    output reg         busy,
    output reg         done,
    output reg         ack,
    output reg  [15:0] read_data,
    output reg         mdc,
    inout  wire        mdio
);
    reg [5:0]  bit_index;
    reg [5:0]  div_count;
    reg        write_latched;
    reg [4:0]  phy_addr_latched;
    reg [4:0]  reg_addr_latched;
    reg [15:0] write_data_latched;
    reg [15:0] read_shift;
    reg        mdio_oe;
    reg        mdio_out;
    wire       mdio_in = mdio;

    assign mdio = mdio_oe ? mdio_out : 1'bz;

    // Clause-22 serial field, MSB first.
    always @* begin
        mdio_oe  = 1'b0;
        mdio_out = 1'b1;
        if (busy) begin
            if (bit_index <= 6'd31) begin
                mdio_oe  = 1'b1;
                mdio_out = 1'b1; // preamble
            end else if (bit_index == 6'd32) begin
                mdio_oe  = 1'b1;
                mdio_out = 1'b0; // start bit 0
            end else if (bit_index == 6'd33) begin
                mdio_oe  = 1'b1;
                mdio_out = 1'b1; // start bit 1
            end else if (bit_index == 6'd34) begin
                mdio_oe  = 1'b1;
                mdio_out = write_latched ? 1'b0 : 1'b1; // op[1]
            end else if (bit_index == 6'd35) begin
                mdio_oe  = 1'b1;
                mdio_out = write_latched ? 1'b1 : 1'b0; // op[0]
            end else if ((bit_index >= 6'd36) && (bit_index <= 6'd40)) begin
                mdio_oe  = 1'b1;
                mdio_out = phy_addr_latched[6'd40 - bit_index];
            end else if ((bit_index >= 6'd41) && (bit_index <= 6'd45)) begin
                mdio_oe  = 1'b1;
                mdio_out = reg_addr_latched[6'd45 - bit_index];
            end else if (bit_index == 6'd46) begin
                if (write_latched) begin
                    mdio_oe  = 1'b1;
                    mdio_out = 1'b1; // write turnaround[1]
                end
                // read turnaround[1] is Z
            end else if (bit_index == 6'd47) begin
                if (write_latched) begin
                    mdio_oe  = 1'b1;
                    mdio_out = 1'b0; // write turnaround[0]
                end
                // read turnaround[0] is driven by the PHY
            end else if (bit_index >= 6'd48) begin
                if (write_latched) begin
                    mdio_oe  = 1'b1;
                    mdio_out = write_data_latched[6'd63 - bit_index];
                end
                // read data is driven by the PHY
            end
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            busy              <= 1'b0;
            done              <= 1'b0;
            ack               <= 1'b0;
            read_data         <= 16'd0;
            mdc               <= 1'b0;
            bit_index         <= 6'd0;
            div_count         <= 6'd0;
            write_latched     <= 1'b0;
            phy_addr_latched  <= 5'd0;
            reg_addr_latched  <= 5'd0;
            write_data_latched<= 16'd0;
            read_shift        <= 16'd0;
        end else begin
            done <= 1'b0;
            if (!busy) begin
                mdc       <= 1'b0;
                div_count <= 6'd0;
                if (start) begin
                    busy               <= 1'b1;
                    bit_index          <= 6'd0;
                    write_latched      <= write_cmd;
                    phy_addr_latched   <= phy_addr_cmd;
                    reg_addr_latched   <= reg_addr_cmd;
                    write_data_latched <= write_data_cmd;
                    read_shift         <= 16'd0;
                    ack                <= 1'b0;
                end
            end else if (div_count == MDC_DIV-1) begin
                div_count <= 6'd0;
                if (!mdc) begin
                    // Rising edge: the PHY samples controller output and
                    // presents/samples the read turnaround/data.
                    mdc <= 1'b1;
                    if (!write_latched && (bit_index == 6'd47))
                        ack <= (mdio_in === 1'b0);
                    if (!write_latched &&
                        (bit_index >= 6'd48) && (bit_index <= 6'd63))
                        read_shift <= {read_shift[14:0], mdio_in};
                end else begin
                    // Falling edge: prepare the next serial bit.
                    mdc <= 1'b0;
                    if (bit_index == 6'd63) begin
                        busy      <= 1'b0;
                        done      <= 1'b1;
                        read_data <= read_shift;
                    end else begin
                        bit_index <= bit_index + 1'b1;
                    end
                end
            end else begin
                div_count <= div_count + 1'b1;
            end
        end
    end
endmodule

//------------------------------------------------------------------------------
// RTL8211F management sequence used by the Pango PG2K reference GMAC driver.
//
// The engine scans all 32 Clause-22 PHY addresses, accepts a valid ID pair,
// then:
//   page 0xD08, reg 0x11 bit 8 = TX delay
//   page 0xD08, reg 0x15 bit 3 = RX delay
//   return to page 0 and poll BMSR
//
// The delay readbacks and link status are exported as a stable diagnostic
// record.  No software or CPU is required.
//------------------------------------------------------------------------------
