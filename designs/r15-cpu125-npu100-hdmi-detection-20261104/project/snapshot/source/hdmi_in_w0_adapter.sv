// Convert the board HDMI receiver's parallel video bus into the frame-marked
// 32-bit stream consumed by DMA4DDR_ctrl_v1 W0.
//
// The official board receiver presents RGB and timing in the pixclk_in
// domain.  The DMA W0 FIFO is asynchronous, so this module deliberately
// keeps all counters and marks in that same input-clock domain.
`timescale 1ns / 1ps

module hdmi_in_w0_adapter #(
    parameter integer H_ACTIVE = 1280,
    parameter integer V_ACTIVE = 720,
    parameter integer VS_ACTIVE_LOW = 1
)(
    input  wire        pixclk_in,
    input  wire        rst_n,
    input  wire        vs_in,
    input  wire        hs_in,
    input  wire        de_in,
    input  wire [7:0]  r_in,
    input  wire [7:0]  g_in,
    input  wire [7:0]  b_in,
    output reg         m_tuser,
    output reg         m_tvalid,
    output reg [15:0]  m_tdata,
    output reg         m_tlast,
    output reg [31:0]  frame_count,
    output reg [31:0]  dropped_timing_count
);
    localparam integer X_BITS = (H_ACTIVE <= 2) ? 1 : $clog2(H_ACTIVE);
    localparam integer Y_BITS = (V_ACTIVE <= 2) ? 1 : $clog2(V_ACTIVE);

    reg [X_BITS-1:0] x_count;
    reg [Y_BITS-1:0] y_count;
    reg              vs_d;
    reg              frame_pending;

    wire vs_start = VS_ACTIVE_LOW ? (vs_d && !vs_in) : (!vs_d && vs_in);
    wire last_pixel = (x_count == H_ACTIVE-1) && (y_count == V_ACTIVE-1);

    // hs_in is consumed as a timing witness.  Pixel coordinates are driven
    // by the configured geometry expected by the DDR frame buffer; this keeps
    // a malformed line from writing outside the configured frame.
    wire unused_hs = hs_in;

    always @(posedge pixclk_in or negedge rst_n) begin
        if (!rst_n) begin
            x_count              <= {X_BITS{1'b0}};
            y_count              <= {Y_BITS{1'b0}};
            vs_d                 <= VS_ACTIVE_LOW ? 1'b1 : 1'b0;
            frame_pending        <= 1'b1;
            m_tuser              <= 1'b0;
            m_tvalid             <= 1'b0;
            m_tdata              <= 16'd0;
            m_tlast              <= 1'b0;
            frame_count          <= 32'd0;
            dropped_timing_count <= 32'd0;
        end else begin
            vs_d     <= vs_in;
            m_tvalid <= de_in;
            m_tuser  <= de_in && frame_pending;
            m_tlast  <= de_in && !frame_pending && last_pixel;
            m_tdata  <= {r_in[7:3], g_in[7:2], b_in[7:3]};

            if (vs_start) begin
                // Re-arm on the receiver's frame-sync edge.  The first
                // active pixel below becomes the AXIS frame head.
                x_count       <= {X_BITS{1'b0}};
                y_count       <= {Y_BITS{1'b0}};
                frame_pending <= 1'b1;
            end

            if (de_in) begin
                if (frame_pending) begin
                    frame_pending <= 1'b0;
                    frame_count   <= frame_count + 1'b1;
                end

                if (last_pixel) begin
                    // A geometry-qualified rollover also re-arms the next
                    // frame if VSYNC is absent or has the opposite polarity.
                    x_count       <= {X_BITS{1'b0}};
                    y_count       <= {Y_BITS{1'b0}};
                    frame_pending <= 1'b1;
                end else if (x_count == H_ACTIVE-1) begin
                    x_count <= {X_BITS{1'b0}};
                    if (y_count < V_ACTIVE-1)
                        y_count <= y_count + 1'b1;
                    else begin
                        y_count              <= {Y_BITS{1'b0}};
                        frame_pending        <= 1'b1;
                        dropped_timing_count <= dropped_timing_count + 1'b1;
                    end
                end else begin
                    x_count <= x_count + 1'b1;
                end
            end
        end
    end
endmodule
