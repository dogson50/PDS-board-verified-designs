// Self-contained simulation/synthesis model of the C09/B044 shared-DMA seam.
//
// It intentionally has no vendor primitives.  The model captures the
// externally observable contracts that can be proven without a board:
// Ethernet packet admission, RGB565 W0 framing, a dual-port DDR frame buffer,
// R0/HDMI readout, and concurrent CPU/SD/UART traffic outside the video
// reservation.  The vendor PDS top uses the same W0/R0 framing and address
// reservation, while this model makes the data proof fast and reproducible.
`timescale 1ns/1ps

module integration_stream_fabric #(
    parameter integer H_ACTIVE = 16,
    parameter integer V_ACTIVE = 8,
    parameter integer VIDEO_BASE = 32'h8000_0000,
    parameter integer VIDEO_BYTES = H_ACTIVE * V_ACTIVE * 2
) (
    input  wire        rx_clk,
    input  wire        ddr_clk,
    input  wire        cpu_clk,
    input  wire        video_clk,
    input  wire        rst_n,

    // GMII bytes after the RGMII DDR input sampler. Packet format:
    // 56 49 44 30, frame_id[15:8], frame_id[7:0], width[15:8],
    // height[15:8], height[7:0], followed by big-endian RGB565 pixels.
    input  wire [7:0]  rx_data,
    input  wire        rx_valid,
    input  wire        rx_last,
    input  wire        rx_error,

    // C09-style CPU traffic. Addresses inside VIDEO_BASE..VIDEO_BASE+SIZE
    // are rejected and counted, enforcing the uncached video reservation.
    input  wire        cpu_wr_valid,
    input  wire [31:0] cpu_wr_addr,
    input  wire [31:0] cpu_wr_data,
    output reg         cpu_wr_ready,
    input  wire        cpu_rd_valid,
    input  wire [31:0] cpu_rd_addr,
    output reg         cpu_rd_ready,
    output reg  [31:0] cpu_rd_data,
    output reg         cpu_rd_data_valid,
    input  wire        uart_event,
    input  wire        sd_dma_event,

    // W0 accepted stream (rx/DDR seam observability).
    output reg         w0_tuser,
    output reg         w0_tvalid,
    output reg  [31:0] w0_tdata,
    output reg         w0_tlast,
    // R0/HDMI stream (video clock domain).
    output reg         r0_tuser,
    output reg         r0_tvalid,
    output reg  [31:0] r0_tdata,
    output reg         r0_tlast,
    output reg         hdmi_valid,
    output reg  [15:0] hdmi_rgb565,

    output reg  [31:0] accepted_frames,
    output reg  [31:0] dropped_frames,
    output reg  [31:0] accepted_pixels,
    output reg  [31:0] crc_error_count,
    output reg  [31:0] w0_frame_count,
    output reg  [31:0] r0_frame_count,
    output reg  [31:0] r0_pixel_count,
    output reg  [31:0] cpu_ops,
    output reg  [31:0] cpu_collision_count,
    output reg  [31:0] uart_event_count,
    output reg  [31:0] sd_dma_event_count
);
    localparam integer FRAME_PIXELS = H_ACTIVE * V_ACTIVE;
    localparam integer ADDR_W = (FRAME_PIXELS <= 2) ? 1 : $clog2(FRAME_PIXELS);

    reg [15:0] ddr_video_mem [0:FRAME_PIXELS-1];
    reg [31:0] cpu_mem [0:1023];
    reg commit_rx;
    reg commit_d1, commit_d2, commit_seen;

    localparam [2:0] S_IDLE=3'd0, S_HDR=3'd1, S_PAYLOAD=3'd2,
                     S_DROP=3'd3;
    reg [2:0] state;
    reg [3:0] hdr_count;
    reg [15:0] frame_id;
    reg [15:0] width_rx, height_rx;
    reg [15:0] pixel_index;
    reg [7:0] pixel_hi;
    reg packet_bad;

    wire video_addr_hit = (cpu_wr_addr >= VIDEO_BASE) &&
                          (cpu_wr_addr < (VIDEO_BASE + VIDEO_BYTES));
    wire video_rd_hit = (cpu_rd_addr >= VIDEO_BASE) &&
                        (cpu_rd_addr < (VIDEO_BASE + VIDEO_BYTES));

    // The UDP/RGB565 parser and W0 writer.  The memory write models the
    // shared DDR arbiter after W0 admission; it is dual-port with video_clk.
    always @(posedge rx_clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= S_IDLE; hdr_count <= 0; pixel_index <= 0; pixel_hi <= 0;
            packet_bad <= 1'b0; commit_rx <= 1'b0;
            accepted_frames <= 0; dropped_frames <= 0; accepted_pixels <= 0;
            crc_error_count <= 0; w0_frame_count <= 0;
            w0_tuser <= 0; w0_tvalid <= 0; w0_tdata <= 0; w0_tlast <= 0;
        end else begin
            w0_tvalid <= 1'b0;
            w0_tuser <= 1'b0;
            w0_tlast <= 1'b0;
            if (rx_valid) begin
                if (rx_error) packet_bad <= 1'b1;
                case (state)
                    S_IDLE: begin
                        packet_bad <= rx_error;
                        hdr_count <= 4'd1;
                        state <= (rx_data == 8'h56) ? S_HDR : S_DROP;
                    end
                    S_HDR: begin
                        case (hdr_count)
                            4'd1: if (rx_data != 8'h49) packet_bad <= 1'b1;
                            4'd2: if (rx_data != 8'h44) packet_bad <= 1'b1;
                            4'd3: if (rx_data != 8'h30) packet_bad <= 1'b1;
                            4'd4: frame_id[15:8] <= rx_data;
                            4'd5: frame_id[7:0] <= rx_data;
                            4'd6: width_rx[15:8] <= rx_data;
                            4'd7: width_rx[7:0] <= rx_data;
                            4'd8: height_rx[15:8] <= rx_data;
                            4'd9: begin
                                height_rx[7:0] <= rx_data;
                                pixel_index <= 0;
                                state <= S_PAYLOAD;
                                if ((width_rx != H_ACTIVE) ||
                                    ({height_rx[15:8],rx_data} != V_ACTIVE))
                                    packet_bad <= 1'b1;
                            end
                            default: packet_bad <= 1'b1;
                        endcase
                        hdr_count <= hdr_count + 1'b1;
                    end
                    S_PAYLOAD: begin
                        if (!pixel_index[0]) begin
                            pixel_hi <= rx_data;
                        end else begin
                            if (pixel_index[15:1] < FRAME_PIXELS) begin
                                ddr_video_mem[pixel_index[15:1]] <= {pixel_hi,rx_data};
                                w0_tdata <= {16'h0,pixel_hi,rx_data};
                                w0_tuser <= (pixel_index == 16'd1);
                                w0_tlast <= (pixel_index[15:1] == FRAME_PIXELS-1);
                                w0_tvalid <= !packet_bad;
                                if (!packet_bad) accepted_pixels <= accepted_pixels + 1'b1;
                            end else begin
                                packet_bad <= 1'b1;
                            end
                        end
                        pixel_index <= pixel_index + 1'b1;
                        if (rx_last) begin
                            if (packet_bad || (pixel_index[15:1] != FRAME_PIXELS-1)) begin
                                dropped_frames <= dropped_frames + 1'b1;
                                if (rx_error || packet_bad) crc_error_count <= crc_error_count + 1'b1;
                            end else begin
                                accepted_frames <= accepted_frames + 1'b1;
                                w0_frame_count <= w0_frame_count + 1'b1;
                                commit_rx <= ~commit_rx;
                            end
                            state <= S_IDLE;
                            hdr_count <= 0;
                            pixel_index <= 0;
                            packet_bad <= 1'b0;
                        end
                    end
                    default: begin
                        if (rx_last) begin
                            dropped_frames <= dropped_frames + 1'b1;
                            crc_error_count <= crc_error_count + 1'b1;
                            state <= S_IDLE; hdr_count <= 0; packet_bad <= 1'b0;
                        end
                    end
                endcase
            end
        end
    end

    // CDC synchronizer for frame ownership. The frame buffer itself is a
    // true dual-port model; only the commit token crosses the clock boundary.
    reg [ADDR_W:0] read_index;
    reg             reading;
    always @(posedge video_clk or negedge rst_n) begin
        if (!rst_n) begin
            commit_d1 <= 0; commit_d2 <= 0; commit_seen <= 0;
            read_index <= 0; reading <= 0;
            r0_tuser <= 0; r0_tvalid <= 0; r0_tdata <= 0; r0_tlast <= 0;
            hdmi_valid <= 0; hdmi_rgb565 <= 0; r0_frame_count <= 0; r0_pixel_count <= 0;
        end else begin
            commit_d1 <= commit_rx;
            commit_d2 <= commit_d1;
            r0_tvalid <= 1'b0; r0_tuser <= 1'b0; r0_tlast <= 1'b0; hdmi_valid <= 1'b0;
            if (!reading && (commit_d2 != commit_seen)) begin
                commit_seen <= commit_d2;
                read_index <= 0;
                reading <= 1'b1;
                r0_frame_count <= r0_frame_count + 1'b1;
            end else if (reading) begin
                r0_tvalid <= 1'b1;
                r0_tuser <= (read_index == 0);
                r0_tlast <= (read_index == FRAME_PIXELS-1);
                r0_tdata <= {16'h0,ddr_video_mem[read_index]};
                hdmi_rgb565 <= ddr_video_mem[read_index];
                hdmi_valid <= 1'b1;
                r0_pixel_count <= r0_pixel_count + 1'b1;
                if (read_index == FRAME_PIXELS-1) begin
                    reading <= 1'b0;
                    read_index <= 0;
                end else read_index <= read_index + 1'b1;
            end
        end
    end

    // CPU/cache, UART and SD traffic share the application clock but use a
    // disjoint memory range from the video reservation.
    always @(posedge cpu_clk or negedge rst_n) begin
        if (!rst_n) begin
            cpu_wr_ready <= 1'b0; cpu_rd_ready <= 1'b0; cpu_rd_data <= 0;
            cpu_rd_data_valid <= 1'b0; cpu_ops <= 0; cpu_collision_count <= 0;
            uart_event_count <= 0; sd_dma_event_count <= 0;
        end else begin
            cpu_wr_ready <= 1'b1;
            cpu_rd_ready <= 1'b1;
            cpu_rd_data_valid <= 1'b0;
            if (uart_event) uart_event_count <= uart_event_count + 1'b1;
            if (sd_dma_event) sd_dma_event_count <= sd_dma_event_count + 1'b1;
            if (cpu_wr_valid && cpu_wr_ready) begin
                cpu_ops <= cpu_ops + 1'b1;
                if (video_addr_hit) cpu_collision_count <= cpu_collision_count + 1'b1;
                else if (cpu_wr_addr[11:2] < 1024) cpu_mem[cpu_wr_addr[11:2]] <= cpu_wr_data;
            end
            if (cpu_rd_valid && cpu_rd_ready) begin
                cpu_ops <= cpu_ops + 1'b1;
                cpu_rd_data_valid <= 1'b1;
                if (video_rd_hit) begin
                    cpu_collision_count <= cpu_collision_count + 1'b1;
                    cpu_rd_data <= 32'hDEAD_C09E;
                end else if (cpu_rd_addr[11:2] < 1024) cpu_rd_data <= cpu_mem[cpu_rd_addr[11:2]];
                else cpu_rd_data <= 32'hBAD0_0000;
            end
        end
    end
endmodule
