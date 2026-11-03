//------------------------------------------------------------------------------
// rtl8211f_mdio_init.v
//
// Receive-side RTL8211E/F management for the Ethernet RX-only design.
// It does not generate Ethernet packets or an RGMII TX data path. Its purpose
// is to select and verify the PHY RX delay mode required by pgl_rgmii_rx.
// The MDIO pins remain because removing PHY management would make a cold boot
// depend on an unverified strap or stale PHY register state.
//------------------------------------------------------------------------------
`timescale 1ns / 1ps

module rtl8211f_mdio_init #(
    parameter integer RX_DELAY_ENABLE = 0,
    parameter integer STARTUP_WAIT_CYCLES = 12_500_000,
    parameter integer POLL_PERIOD_CYCLES  = 12_500_000
) (
    input  wire        clk,
    input  wire        rst_n,
    output wire        mdc,
    inout  wire        mdio,
    output reg         init_done,
    output reg         phy_found,
    output reg  [15:0] phy_id1,
    output reg  [15:0] phy_id2,
    output reg  [15:0] phy_bmsr,
    output reg  [15:0] phy_delay_tx,
    output reg  [15:0] phy_delay_rx,
    output wire [31:0] diag_status
);
    localparam [7:0] ST_WAIT       = 8'h01;
    localparam [7:0] ST_SCAN_ID1   = 8'h10;
    localparam [7:0] ST_SCAN_ID2   = 8'h11;
    localparam [7:0] ST_PAGE_WRITE  = 8'h20;
    localparam [7:0] ST_D11_READ   = 8'h21;
    localparam [7:0] ST_D11_WRITE  = 8'h22;
    localparam [7:0] ST_D15_READ   = 8'h23;
    localparam [7:0] ST_D15_WRITE  = 8'h24;
    localparam [7:0] ST_D11_VERIFY = 8'h25;
    localparam [7:0] ST_D15_VERIFY = 8'h26;
    localparam [7:0] ST_PAGE0      = 8'h27;
    localparam [7:0] ST_PAGE_WAIT  = 8'h28;
    localparam [7:0] ST_BMCR_READ  = 8'h32;
    localparam [7:0] ST_BMCR_WRITE = 8'h33;
    localparam [7:0] ST_BMCR_POLL  = 8'h34;
    localparam [7:0] ST_BMCR_WAIT  = 8'h35;
    localparam [7:0] ST_BMSR1      = 8'h30;
    localparam [7:0] ST_BMSR2      = 8'h31;
    localparam [7:0] ST_POLL_WAIT  = 8'h40;
    localparam [7:0] ST_POLL_READ  = 8'h41;
    localparam [7:0] ST_POST_PAGE  = 8'h50;
    localparam [7:0] ST_POST_TX    = 8'h51;
    localparam [7:0] ST_POST_RX    = 8'h52;
    localparam [7:0] ST_POST_PAGE0 = 8'h53;
    localparam [7:0] ST_E_EXT      = 8'h60;
    localparam [7:0] ST_E_READ     = 8'h61;
    localparam [7:0] ST_E_WRITE    = 8'h62;
    localparam [7:0] ST_E_VERIFY   = 8'h63;
    localparam [7:0] ST_E_DONE     = 8'h64;
    localparam [7:0] ST_ERROR      = 8'hE0;

    reg [7:0]  state;
    reg [24:0] wait_count;
    reg [24:0] poll_count;
    reg [24:0] phy_reset_wait_count;
    reg [4:0]  scan_addr;
    reg [15:0] scan_id1;
    reg        scan_id1_ack;
    reg [15:0] delay_tx_work;
    reg [15:0] delay_rx_work;
    reg [15:0] bmcr_work;
    reg        link_up;
    reg        tx_delay_ok;
    reg        rx_delay_ok;
    reg        mdio_error;
    reg [4:0]  selected_addr;
    reg        post_reset;
    wire is_e = phy_id2 == 16'hc915;

    reg        mdio_start;
    reg        mdio_write;
    reg [4:0]  mdio_phy_addr;
    reg [4:0]  mdio_reg_addr;
    reg [15:0] mdio_write_data;
    wire       mdio_busy;
    wire       mdio_done;
    wire       mdio_ack;
    wire [15:0] mdio_read_data;

    mdio_clause22_master u_mdio (
        .clk            (clk),
        .rst_n          (rst_n),
        .start          (mdio_start),
        .write_cmd      (mdio_write),
        .phy_addr_cmd   (mdio_phy_addr),
        .reg_addr_cmd   (mdio_reg_addr),
        .write_data_cmd (mdio_write_data),
        .busy           (mdio_busy),
        .done           (mdio_done),
        .ack            (mdio_ack),
        .read_data      (mdio_read_data),
        .mdc            (mdc),
        .mdio           (mdio)
    );

    wire [7:0] status_low = {
        2'b00, mdio_error, rx_delay_ok, tx_delay_ok, link_up,
        phy_found, init_done
    };
    assign diag_status = {
        state, 3'b000, selected_addr, 8'h00, status_low
    };

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state          <= ST_WAIT;
            wait_count     <= 25'd0;
            poll_count     <= 25'd0;
            phy_reset_wait_count <= 25'd0;
            scan_addr      <= 5'd0;
            scan_id1       <= 16'd0;
            scan_id1_ack   <= 1'b0;
            delay_tx_work  <= 16'd0;
            delay_rx_work  <= 16'd0;
            bmcr_work      <= 16'd0;
            init_done      <= 1'b0;
            phy_found      <= 1'b0;
            phy_id1        <= 16'd0;
            phy_id2        <= 16'd0;
            phy_bmsr       <= 16'd0;
            phy_delay_tx   <= 16'd0;
            phy_delay_rx   <= 16'd0;
            link_up        <= 1'b0;
            tx_delay_ok    <= 1'b0;
            rx_delay_ok    <= 1'b0;
            mdio_error     <= 1'b0;
            selected_addr  <= 5'd0;
            post_reset     <= 1'b0;
            mdio_start     <= 1'b0;
            mdio_write     <= 1'b0;
            mdio_phy_addr  <= 5'd0;
            mdio_reg_addr  <= 5'd0;
            mdio_write_data<= 16'd0;
        end else begin
            mdio_start <= 1'b0;
            case (state)
                ST_WAIT: begin
                    if (wait_count < STARTUP_WAIT_CYCLES-1)
                        wait_count <= wait_count + 1'b1;
                    else
                        state <= ST_SCAN_ID1;
                end

                ST_SCAN_ID1: begin
                    if (!mdio_busy) begin
                        mdio_start    <= 1'b1;
                        mdio_write    <= 1'b0;
                        mdio_phy_addr <= scan_addr;
                        mdio_reg_addr <= 5'd2;
                        state         <= ST_SCAN_ID2;
                    end
                end

                ST_SCAN_ID2: begin
                    if (mdio_done) begin
                        scan_id1     <= mdio_read_data;
                        scan_id1_ack <= mdio_ack;
                        if (!mdio_ack ||
                            (mdio_read_data == 16'h0000) ||
                            (mdio_read_data == 16'hffff)) begin
                            if (scan_addr == 5'd31) begin
                                mdio_error <= 1'b1;
                                state      <= ST_ERROR;
                            end else begin
                                scan_addr <= scan_addr + 1'b1;
                                state     <= ST_SCAN_ID1;
                            end
                        end else begin
                            // Read ID2 only after a plausible ID1.
                            mdio_start    <= 1'b1;
                            mdio_write    <= 1'b0;
                            mdio_phy_addr <= scan_addr;
                            mdio_reg_addr <= 5'd3;
                            state         <= ST_PAGE_WRITE;
                        end
                    end
                end

                // This state is the ID2 wait on entry, and the page-write
                // issue state after the ID2 has completed.
                ST_PAGE_WRITE: begin
                    if (mdio_done) begin
                        if (!mdio_ack ||
                            (mdio_read_data == 16'h0000) ||
                            (mdio_read_data == 16'hffff)) begin
                            if (scan_addr == 5'd31) begin
                                mdio_error <= 1'b1;
                                state      <= ST_ERROR;
                            end else begin
                                scan_addr <= scan_addr + 1'b1;
                                state     <= ST_SCAN_ID1;
                            end
                        end else begin
                            phy_found     <= 1'b1;
                            selected_addr <= scan_addr;
                            phy_id1       <= scan_id1;
                            phy_id2       <= mdio_read_data;
                            if (scan_id1 != 16'h001c ||
                                (mdio_read_data != 16'hc915 && mdio_read_data != 16'hc916)) begin
                                // Exact Linux v6.12 IDs; unknown models receive no writes.
                                mdio_error <= 1'b1;
                                state      <= ST_ERROR;
                            end else begin
                                mdio_start     <= 1'b1;
                                mdio_write     <= 1'b1;
                                mdio_phy_addr  <= scan_addr;
                                mdio_reg_addr  <= 5'd31;
                                mdio_write_data<= mdio_read_data == 16'hc915 ? 16'h0007 : 16'h0d08;
                                state          <= mdio_read_data == 16'hc915 ? ST_E_EXT : ST_PAGE_WAIT;
                            end
                        end
                    end
                end

                ST_PAGE_WAIT: begin
                    if (mdio_done) begin
                        mdio_start     <= 1'b1;
                        mdio_write     <= 1'b0;
                        mdio_phy_addr  <= selected_addr;
                        mdio_reg_addr  <= 5'h11;
                        state          <= ST_D11_READ;
                    end
                end

                ST_D11_READ: begin
                    if (mdio_done) begin
                        if (!mdio_ack) begin
                            mdio_error <= 1'b1;
                            state      <= ST_ERROR;
                        end else begin
                            // Preserve the existing TX-ID policy for RTL8211F.
                            delay_tx_work <= mdio_read_data | 16'h0100;
                            mdio_start    <= 1'b1;
                            mdio_write    <= 1'b1;
                            mdio_phy_addr <= selected_addr;
                            mdio_reg_addr <= 5'h11;
                            mdio_write_data <= mdio_read_data | 16'h0100;
                            state         <= ST_D11_WRITE;
                        end
                    end
                end

                ST_D11_WRITE: begin
                    if (mdio_done) begin
                        mdio_start     <= 1'b1;
                        mdio_write     <= 1'b0;
                        mdio_phy_addr  <= selected_addr;
                        mdio_reg_addr  <= 5'h15;
                        state          <= ST_D15_READ;
                    end
                end

                ST_D15_READ: begin
                    if (mdio_done) begin
                        if (!mdio_ack) begin
                            mdio_error <= 1'b1;
                            state      <= ST_ERROR;
                        end else begin
                            // Select the RX mode together with the FPGA
                            // clock topology and its external timing model.
                            delay_rx_work <= (mdio_read_data & ~16'h0008) |
                                             (RX_DELAY_ENABLE ? 16'h0008 : 16'h0000);
                            mdio_start    <= 1'b1;
                            mdio_write    <= 1'b1;
                            mdio_phy_addr <= selected_addr;
                            mdio_reg_addr <= 5'h15;
                            mdio_write_data <= (mdio_read_data & ~16'h0008) |
                                               (RX_DELAY_ENABLE ? 16'h0008 : 16'h0000);
                            state         <= ST_D15_WRITE;
                        end
                    end
                end

                ST_D15_WRITE: begin
                    if (mdio_done) begin
                        mdio_start     <= 1'b1;
                        mdio_write     <= 1'b0;
                        mdio_phy_addr  <= selected_addr;
                        mdio_reg_addr  <= 5'h11;
                        state          <= ST_D11_VERIFY;
                    end
                end

                ST_D11_VERIFY: begin
                    if (mdio_done) begin
                        if (!mdio_ack) begin
                            mdio_error <= 1'b1;
                            state      <= ST_ERROR;
                        end else begin
                            phy_delay_tx <= mdio_read_data;
                            tx_delay_ok  <= mdio_read_data[8];
                            mdio_start   <= 1'b1;
                            mdio_write   <= 1'b0;
                            mdio_phy_addr<= selected_addr;
                            mdio_reg_addr<= 5'h15;
                            state        <= ST_D15_VERIFY;
                        end
                    end
                end

                ST_D15_VERIFY: begin
                    if (mdio_done) begin
                        if (!mdio_ack) begin
                            mdio_error <= 1'b1;
                            state      <= ST_ERROR;
                        end else begin
                            phy_delay_rx <= mdio_read_data;
                            rx_delay_ok  <= (mdio_read_data[3] == (RX_DELAY_ENABLE != 0));
                            mdio_start   <= 1'b1;
                            mdio_write   <= 1'b1;
                            mdio_phy_addr<= selected_addr;
                            mdio_reg_addr<= 5'd31;
                            mdio_write_data<= 16'h0000;
                            state        <= ST_PAGE0;
                        end
                    end
                end

                ST_PAGE0: begin
                    if (mdio_done) begin
                        mdio_start    <= 1'b1;
                        mdio_write    <= 1'b0;
                        mdio_phy_addr <= selected_addr;
                        mdio_reg_addr <= 5'd0;
                        state         <= ST_BMCR_READ;
                    end
                end

                // Retain this project's existing reset sequence for now.
                // Upstream Linux does not reset in its RGMII-delay helper;
                // its separate PHYCR2 clock-output change requires reset.
                // ST_POST_* verifies our delay registers after this reset.
                ST_BMCR_READ: begin
                    if (mdio_done) begin
                        if (!mdio_ack) begin
                            mdio_error <= 1'b1;
                            state      <= ST_ERROR;
                        end else begin
                            bmcr_work       <= mdio_read_data;
                            mdio_start       <= 1'b1;
                            mdio_write       <= 1'b1;
                            mdio_phy_addr    <= selected_addr;
                            mdio_reg_addr    <= 5'd0;
                            mdio_write_data  <= mdio_read_data | 16'h8000;
                            state            <= ST_BMCR_WRITE;
                        end
                    end
                end

                ST_BMCR_WRITE: begin
                    if (mdio_done) begin
                        phy_reset_wait_count <= 25'd0;
                        state                 <= ST_BMCR_POLL;
                    end
                end

                ST_BMCR_POLL: begin
                    if (!mdio_busy) begin
                        mdio_start    <= 1'b1;
                        mdio_write    <= 1'b0;
                        mdio_phy_addr <= selected_addr;
                        mdio_reg_addr <= 5'd0;
                        state         <= ST_BMCR_WAIT;
                    end
                end

                ST_BMCR_WAIT: begin
                    if (mdio_done) begin
                        if (!mdio_ack) begin
                            mdio_error <= 1'b1;
                            state      <= ST_ERROR;
                        end else if (!mdio_read_data[15]) begin
                            mdio_start    <= 1'b1;
                            mdio_write    <= 1'b1;
                            mdio_phy_addr <= selected_addr;
                            mdio_reg_addr <= 5'd31;
                            mdio_write_data <= is_e ? 16'h0007 : 16'h0d08;
                            post_reset    <= 1'b1;
                            state         <= is_e ? ST_E_EXT : ST_POST_PAGE;
                        end else if (phy_reset_wait_count < 25'd1_250_000) begin
                            phy_reset_wait_count <= phy_reset_wait_count + 1'b1;
                            state                <= ST_BMCR_POLL;
                        end else begin
                            mdio_error <= 1'b1;
                            mdio_start    <= 1'b1;
                            mdio_write    <= 1'b0;
                            mdio_phy_addr <= selected_addr;
                            mdio_reg_addr <= 5'd1;
                            state         <= ST_BMSR1;
                        end
                    end
                end

                // Read the ACTUAL delay registers after software reset, not
                // just the earlier configuration-write acknowledgement.
                // Do not silently rewrite a mismatch: retain it as evidence.
                ST_POST_PAGE: if (mdio_done) begin
                    mdio_start<=1'b1; mdio_write<=1'b0;
                    mdio_reg_addr<=5'h11; state<=ST_POST_TX;
                end
                ST_POST_TX: if (mdio_done) begin
                    if(!mdio_ack) begin mdio_error<=1'b1;state<=ST_ERROR;end
                    else begin
                        phy_delay_tx<=mdio_read_data;tx_delay_ok<=mdio_read_data[8];
                        mdio_start<=1'b1;mdio_write<=1'b0;
                        mdio_reg_addr<=5'h15;state<=ST_POST_RX;
                    end
                end
                ST_POST_RX: if (mdio_done) begin
                    if(!mdio_ack) begin mdio_error<=1'b1;state<=ST_ERROR;end
                    else begin
                        phy_delay_rx<=mdio_read_data;
                        rx_delay_ok<=(mdio_read_data[3] == (RX_DELAY_ENABLE != 0));
                        mdio_start<=1'b1;mdio_write<=1'b1;
                        mdio_reg_addr<=5'd31;mdio_write_data<=16'd0;state<=ST_POST_PAGE0;
                    end
                end
                ST_POST_PAGE0: if (mdio_done) begin
                    mdio_start<=1'b1;mdio_write<=1'b0;
                    mdio_reg_addr<=5'd1;state<=ST_BMSR1;
                end

                // RTL8211E: page7, extension0xa4, reg0x1c. CTRL_DELAY bit13
                // overrides straps; RX bit12/TX bit11 are unlike F's registers.
                ST_E_EXT: if (mdio_done) begin
                    mdio_start<=1'b1;mdio_write<=1'b1;
                    mdio_reg_addr<=5'h1e;mdio_write_data<=16'h00a4;state<=ST_E_READ;
                end
                ST_E_READ: if (mdio_done) begin
                    mdio_start<=1'b1;mdio_write<=1'b0;
                    mdio_reg_addr<=5'h1c;
                    state<=post_reset ? ST_E_DONE : ST_E_WRITE;
                end
                ST_E_WRITE: if (mdio_done) begin
                    if(!mdio_ack) begin mdio_error<=1'b1;state<=ST_ERROR;end
                    else begin
                        mdio_start<=1'b1;mdio_write<=1'b1;
                        mdio_reg_addr<=5'h1c;
                        mdio_write_data<=(mdio_read_data & ~16'h3800) | 16'h2800 |
                                         (RX_DELAY_ENABLE ? 16'h1000 : 16'h0000);
                        state<=ST_E_VERIFY;
                    end
                end
                ST_E_VERIFY: if (mdio_done) begin
                    mdio_start<=1'b1;mdio_write<=1'b0;
                    mdio_reg_addr<=5'h1c;state<=ST_E_DONE;
                end
                ST_E_DONE: if (mdio_done) begin
                    if(!mdio_ack) begin mdio_error<=1'b1;state<=ST_ERROR;end
                    else begin
                        phy_delay_tx<=mdio_read_data;phy_delay_rx<=mdio_read_data;
                        tx_delay_ok<=mdio_read_data[13] && mdio_read_data[11];
                        rx_delay_ok<=mdio_read_data[13] &&
                                     (mdio_read_data[12] == (RX_DELAY_ENABLE != 0));
                        mdio_start<=1'b1;mdio_write<=1'b1;
                        mdio_reg_addr<=5'd31;mdio_write_data<=16'd0;
                        state<=post_reset ? ST_POST_PAGE0 : ST_PAGE0;
                    end
                end

                ST_BMSR1: begin
                    if (mdio_done) begin
                        mdio_start    <= 1'b1;
                        mdio_write    <= 1'b0;
                        mdio_phy_addr <= selected_addr;
                        mdio_reg_addr <= 5'd1;
                        state         <= ST_BMSR2;
                    end
                end

                ST_BMSR2: begin
                    if (mdio_done) begin
                        if (!mdio_ack || !tx_delay_ok || !rx_delay_ok || mdio_error) begin
                            mdio_error <= 1'b1;
                            state <= ST_ERROR;
                        end else begin
                        phy_bmsr  <= mdio_read_data;
                        link_up   <= mdio_read_data[2];
                        init_done <= 1'b1;
                        poll_count<= 25'd0;
                        state     <= ST_POLL_WAIT;
                        end
                    end
                end

                ST_POLL_WAIT: begin
                    if (poll_count < POLL_PERIOD_CYCLES-1)
                        poll_count <= poll_count + 1'b1;
                    else begin
                        mdio_start    <= 1'b1;
                        mdio_write    <= 1'b0;
                        mdio_phy_addr <= selected_addr;
                        mdio_reg_addr <= 5'd1;
                        state         <= ST_POLL_READ;
                    end
                end

                ST_POLL_READ: begin
                    if (mdio_done) begin
                        if (mdio_ack) begin
                            phy_bmsr <= mdio_read_data;
                            link_up  <= mdio_read_data[2];
                        end else begin
                            mdio_error <= 1'b1;
                        end
                        poll_count <= 25'd0;
                        state      <= ST_POLL_WAIT;
                    end
                end

                ST_ERROR: begin
                    // Preserve the first useful evidence on UART and keep
                    // the management pins idle.  A new FPGA reset retries.
                    state <= ST_ERROR;
                end

                default: state <= ST_ERROR;
            endcase
        end
    end
endmodule
