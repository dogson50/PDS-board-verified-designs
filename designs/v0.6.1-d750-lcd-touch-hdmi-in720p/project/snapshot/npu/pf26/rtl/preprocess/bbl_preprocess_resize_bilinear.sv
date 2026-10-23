`timescale 1ns/1ps

module bbl_resize_line_tdp #(
    parameter integer DEPTH = 1920,
    parameter integer ADDR_W = (DEPTH <= 2) ? 1 : $clog2(DEPTH)
) (
    input wire clk,
    input wire a_we_i,
    input wire [ADDR_W-1:0] a_addr_i,
    input wire [23:0] a_wdata_i,
    output reg [23:0] a_rdata_o,
    input wire b_en_i,
    input wire [ADDR_W-1:0] b_addr_i,
    output reg [23:0] b_rdata_o
);
    (* ram_style = "block" *) reg [23:0] mem_r [0:DEPTH-1];
    always @(posedge clk) begin
        if (a_we_i)
            mem_r[a_addr_i] <= a_wdata_i;
        a_rdata_o <= mem_r[a_addr_i];
        if (b_en_i)
            b_rdata_o <= mem_r[b_addr_i];
    end
endmodule

// Buckyball-Lite R3d streaming bilinear resize core.
//
// Pixel packing is {R,G,B}. The core accepts one raster-ordered RGB888 source
// image and emits one raster-ordered 3-byte/pixel tensor. Padding values are
// already in the output/quantized domain. Bilinear coordinates use unsigned
// Q16.16 phase accumulators; software supplies step_x/step_y so there is no
// divider and no coordinate multiply in the pixel control path.
//
// The functional R3d implementation uses a two-line, odd/even source
// buffer and may backpressure source input while an output row is emitted. It
// proves bounded line-buffer operation and direct local streaming without a
// whole-frame store. A later dual-port/ping-pong revision may overlap row load
// and output without changing the external contract.
module bbl_preprocess_resize_bilinear #(
    parameter integer MAX_SRC_W = 1920
) (
    input  wire               clk_i,
    input  wire               rst_ni,

    input  wire               cfg_valid_i,
    output wire               cfg_ready_o,
    input  wire [15:0]        cfg_src_w_i,
    input  wire [15:0]        cfg_src_h_i,
    input  wire [15:0]        cfg_crop_x_i,
    input  wire [15:0]        cfg_crop_y_i,
    input  wire [15:0]        cfg_crop_w_i,
    input  wire [15:0]        cfg_crop_h_i,
    input  wire [15:0]        cfg_resize_w_i,
    input  wire [15:0]        cfg_resize_h_i,
    input  wire [15:0]        cfg_dst_w_i,
    input  wire [15:0]        cfg_dst_h_i,
    input  wire [15:0]        cfg_pad_left_i,
    input  wire [15:0]        cfg_pad_top_i,
    input  wire [31:0]        cfg_step_x_q16_i,
    input  wire [31:0]        cfg_step_y_q16_i,
    input  wire               cfg_swap_rb_i,
    input  wire signed [31:0] cfg_quant_mul_i,
    input  wire [5:0]         cfg_quant_shift_i,
    input  wire signed [15:0] cfg_zero_point_i,
    input  wire [23:0]        cfg_pad_pixel_i,

    input  wire               s_valid_i,
    output wire               s_ready_o,
    input  wire [23:0]        s_pixel_i,
    input  wire               s_last_i,

    output wire               m_valid_o,
    input  wire               m_ready_i,
    output wire [23:0]        m_pixel_o,
    output wire [15:0]        m_x_o,
    output wire [15:0]        m_y_o,
    output wire               m_first_o,
    output wire               m_last_o,

    output wire               busy_o,
    output reg                done_valid_o,
    output reg  [3:0]         done_status_o
);

    localparam [3:0] ST_IDLE   = 4'd0;
    localparam [3:0] ST_PREP   = 4'd1;
    localparam [3:0] ST_LOAD   = 4'd2;
    localparam [3:0] ST_READ0  = 4'd3;
    localparam [3:0] ST_READ1  = 4'd4;
    localparam [3:0] ST_CALC   = 4'd5;
    localparam [3:0] ST_HOLD   = 4'd6;
    localparam [3:0] ST_DRAIN  = 4'd7;
    localparam [3:0] ST_DONE   = 4'd8;
    localparam [3:0] ST_VERT   = 4'd9;
    localparam [3:0] ST_QUANT  = 4'd10;
    localparam [3:0] ST_QCOMB  = 4'd11;
    localparam [3:0] ST_QSHIFT = 4'd12;
    localparam [3:0] ST_QSAT   = 4'd13;
    // S111: explicit registered vertical-product stage.
    localparam [3:0] ST_VSUM   = 4'd14;

    localparam [3:0] STATUS_OK       = 4'd0;
    localparam [3:0] STATUS_BAD_CFG  = 4'd1;
    localparam [3:0] STATUS_STREAM   = 4'd2;

    reg [3:0] state_r;

    reg [15:0] src_w_r, src_h_r;
    reg [15:0] crop_x_r, crop_y_r, crop_w_r, crop_h_r;
    reg [15:0] resize_w_r, resize_h_r;
    reg [15:0] dst_w_r, dst_h_r;
    reg [15:0] pad_left_r, pad_top_r;
    reg [31:0] step_x_r, step_y_r;
    reg        swap_rb_r;
    reg signed [31:0] quant_mul_r;
    reg [5:0] quant_shift_r;
    reg signed [15:0] zero_point_r;
    reg        quant_identity_r;
    reg [23:0] pad_pixel_r;

    localparam integer LINE_ADDR_W = (MAX_SRC_W <= 2) ? 1 : $clog2(MAX_SRC_W);
    wire line_write_w = (state_r == ST_LOAD) && s_valid_i;
    wire [LINE_ADDR_W-1:0] line_a_addr_w = line_write_w ?
        load_x_r[LINE_ADDR_W-1:0] : sample_x0_r[LINE_ADDR_W-1:0];
    wire [LINE_ADDR_W-1:0] line_b_addr_w = sample_x1_r[LINE_ADDR_W-1:0];
    wire [23:0] line_even_a_w,line_even_b_w,line_odd_a_w,line_odd_b_w;

    bbl_resize_line_tdp #(.DEPTH(MAX_SRC_W),.ADDR_W(LINE_ADDR_W)) u_line_even (
        .clk(clk_i),.a_we_i(line_write_w && !load_y_r[0]),
        .a_addr_i(line_a_addr_w),.a_wdata_i(s_pixel_i),.a_rdata_o(line_even_a_w),
        .b_en_i(1'b1),.b_addr_i(line_b_addr_w),.b_rdata_o(line_even_b_w));
    bbl_resize_line_tdp #(.DEPTH(MAX_SRC_W),.ADDR_W(LINE_ADDR_W)) u_line_odd (
        .clk(clk_i),.a_we_i(line_write_w && load_y_r[0]),
        .a_addr_i(line_a_addr_w),.a_wdata_i(s_pixel_i),.a_rdata_o(line_odd_a_w),
        .b_en_i(1'b1),.b_addr_i(line_b_addr_w),.b_rdata_o(line_odd_b_w));

    reg [15:0] load_x_r, load_y_r;
    reg [16:0] loaded_rows_r;
    reg        input_complete_r;

    reg [15:0] dst_x_r, dst_y_r;
    reg [47:0] x_phase_r, y_phase_r;

    reg [15:0] sample_x0_r, sample_x1_r;
    reg [15:0] sample_y0_r, sample_y1_r;
    reg [15:0] frac_x_r, frac_y_r;
    reg [23:0] p00_r, p01_r, p10_r, p11_r;
    reg [25:0] h0_r_r,h1_r_r,h0_g_r,h1_g_r,h0_b_r,h1_b_r;
    // Bundle the vertical weights with the horizontal samples, then register
    // each product before the final add/round stage.  The FSM state is the
    // transaction tag, so data and control cannot become misaligned.
    reg [16:0] wy0_r,wy1_r;
    reg [42:0] vert0_r_r,vert1_r_r;
    reg [42:0] vert0_g_r,vert1_g_r;
    reg [42:0] vert0_b_r,vert1_b_r;
    reg [7:0] interp_r_r,interp_g_r,interp_b_r;

    // The generic quantizer is deliberately staged.  An 8x32 signed multiply
    // is decomposed into unsigned-low and signed-high 8x16 partial products,
    // then combined into the exact 40-bit product before shift and saturation.
    reg        [23:0] quant_lo_r_r, quant_lo_g_r, quant_lo_b_r;
    reg signed [23:0] quant_hi_r_r, quant_hi_g_r, quant_hi_b_r;
    reg signed [39:0] quant_product_r_r, quant_product_g_r, quant_product_b_r;
    reg signed [39:0] quant_scaled_r_r, quant_scaled_g_r, quant_scaled_b_r;

    reg [23:0] out_pixel_r;
    reg        out_content_r;
    reg [3:0]  status_r;

    wire [31:0] y_integer_w = y_phase_r[47:16];
    wire [31:0] x_integer_w = x_phase_r[47:16];
    wire [15:0] y0_relative_w = (y_integer_w >= crop_h_r) ? (crop_h_r - 16'd1) : y_integer_w[15:0];
    wire [15:0] x0_relative_w = (x_integer_w >= crop_w_r) ? (crop_w_r - 16'd1) : x_integer_w[15:0];
    wire [15:0] y1_relative_w = (y0_relative_w + 16'd1 >= crop_h_r) ? y0_relative_w : (y0_relative_w + 16'd1);
    wire [15:0] x1_relative_w = (x0_relative_w + 16'd1 >= crop_w_r) ? x0_relative_w : (x0_relative_w + 16'd1);
    wire [15:0] y0_clamped_w = crop_y_r + y0_relative_w;
    wire [15:0] y1_clamped_w = crop_y_r + y1_relative_w;
    wire [15:0] x0_clamped_w = crop_x_r + x0_relative_w;
    wire [15:0] x1_clamped_w = crop_x_r + x1_relative_w;
    wire [15:0] y_frac_clamped_w = (y_integer_w >= crop_h_r) ? 16'd0 : y_phase_r[15:0];
    wire [15:0] x_frac_clamped_w = (x_integer_w >= crop_w_r) ? 16'd0 : x_phase_r[15:0];

    wire row_is_content_w = (dst_y_r >= pad_top_r) &&
                            (dst_y_r < (pad_top_r + resize_h_r));
    wire col_is_content_w = (dst_x_r >= pad_left_r) &&
                            (dst_x_r < (pad_left_r + resize_w_r));
    wire pixel_is_content_w = row_is_content_w && col_is_content_w;
    wire current_is_last_w = (dst_x_r == dst_w_r - 16'd1) &&
                             (dst_y_r == dst_h_r - 16'd1);
    wire expected_input_last_w = (load_x_r == src_w_r - 16'd1) &&
                                 (load_y_r == src_h_r - 16'd1);

    assign cfg_ready_o = (state_r == ST_IDLE);
    assign s_ready_o   = (state_r == ST_LOAD) || (state_r == ST_DRAIN);
    assign m_valid_o   = (state_r == ST_HOLD);
    assign m_pixel_o   = out_pixel_r;
    assign m_x_o       = dst_x_r;
    assign m_y_o       = dst_y_r;
    assign m_first_o   = (dst_x_r == 16'd0) && (dst_y_r == 16'd0);
    assign m_last_o    = current_is_last_w;
    assign busy_o      = (state_r != ST_IDLE);

    // If mul == 2^shift, (pix * mul) >>> shift is exactly pix.
    // This is the configuration used by the performance-critical workloads,
    // so it retains the existing ST_QUANT -> ST_HOLD latency.
    function automatic [7:0] quant8_identity;
        input [7:0] pix;
        input signed [15:0] zp;
        reg signed [16:0] q;
        begin
            q = $signed({1'b0, pix}) + zp;
            if (q > 17'sd127)
                quant8_identity = 8'h7f;
            else if (q < -17'sd128)
                quant8_identity = 8'h80;
            else
                quant8_identity = q[7:0];
        end
    endfunction

    function automatic signed [39:0] quant_shift40;
        input signed [39:0] product;
        input [5:0] shift;
        begin
            // A signed 8x32 product occupies at most 40 bits.  Any arithmetic
            // shift of 40 or more therefore reduces exactly to the sign bit.
            if (shift >= 6'd40)
                quant_shift40 = product[39] ? -40'sd1 : 40'sd0;
            else
                quant_shift40 = product >>> shift;
        end
    endfunction

    function automatic [7:0] quant8_scaled40;
        input signed [39:0] scaled;
        input signed [15:0] zp;
        reg signed [16:0] upper;
        reg signed [16:0] lower;
        reg signed [39:0] upper_ext;
        reg signed [39:0] lower_ext;
        begin
            // Compare the pre-zero-point value against transformed 17-bit
            // thresholds.  In the in-range case only the low byte of the sum
            // is needed, avoiding a 40-bit add in the output path.
            upper = 17'sd127 - zp;
            lower = -17'sd128 - zp;
            upper_ext = {{23{upper[16]}}, upper};
            lower_ext = {{23{lower[16]}}, lower};
            if (scaled > upper_ext)
                quant8_scaled40 = 8'h7f;
            else if (scaled < lower_ext)
                quant8_scaled40 = 8'h80;
            else
                quant8_scaled40 = scaled[7:0] + zp[7:0];
        end
    endfunction

    wire [16:0] wx0_w = 17'd65536 - {1'b0,frac_x_r};
    wire [16:0] wx1_w = {1'b0,frac_x_r};
    wire [25:0] h0_r_w = p00_r[23:16]*wx0_w + p01_r[23:16]*wx1_w;
    wire [25:0] h1_r_w = p10_r[23:16]*wx0_w + p11_r[23:16]*wx1_w;
    wire [25:0] h0_g_w = p00_r[15:8]*wx0_w + p01_r[15:8]*wx1_w;
    wire [25:0] h1_g_w = p10_r[15:8]*wx0_w + p11_r[15:8]*wx1_w;
    wire [25:0] h0_b_w = p00_r[7:0]*wx0_w + p01_r[7:0]*wx1_w;
    wire [25:0] h1_b_w = p10_r[7:0]*wx0_w + p11_r[7:0]*wx1_w;

    // S111 separates the former complement -> multiply -> add -> round cone
    // into weight capture, registered products, and a final 44-bit sum.
    wire [42:0] vert0_r_w = h0_r_r * wy0_r;
    wire [42:0] vert1_r_w = h1_r_r * wy1_r;
    wire [42:0] vert0_g_w = h0_g_r * wy0_r;
    wire [42:0] vert1_g_w = h1_g_r * wy1_r;
    wire [42:0] vert0_b_w = h0_b_r * wy0_r;
    wire [42:0] vert1_b_w = h1_b_r * wy1_r;
    wire [43:0] v_r_w = {1'b0,vert0_r_r} + {1'b0,vert1_r_r} + 44'd2147483648;
    wire [43:0] v_g_w = {1'b0,vert0_g_r} + {1'b0,vert1_g_r} + 44'd2147483648;
    wire [43:0] v_b_w = {1'b0,vert0_b_r} + {1'b0,vert1_b_r} + 44'd2147483648;

    // The ST_VERT boundary stores channels in final output order.  Keeping the
    // R/B selection on this side of the register prevents swap_rb_r from
    // entering either quantization path.
    wire [7:0] quant_fast_r_w = quant8_identity(interp_r_r, zero_point_r);
    wire [7:0] quant_fast_g_w = quant8_identity(interp_g_r, zero_point_r);
    wire [7:0] quant_fast_b_w = quant8_identity(interp_b_r, zero_point_r);

    wire [23:0] quant_lo_r_w = interp_r_r * quant_mul_r[15:0];
    wire [23:0] quant_lo_g_w = interp_g_r * quant_mul_r[15:0];
    wire [23:0] quant_lo_b_w = interp_b_r * quant_mul_r[15:0];
    wire signed [23:0] quant_hi_r_w = $signed({1'b0, interp_r_r}) * $signed(quant_mul_r[31:16]);
    wire signed [23:0] quant_hi_g_w = $signed({1'b0, interp_g_r}) * $signed(quant_mul_r[31:16]);
    wire signed [23:0] quant_hi_b_w = $signed({1'b0, interp_b_r}) * $signed(quant_mul_r[31:16]);

    wire signed [39:0] quant_hi_r_ext_w = {{16{quant_hi_r_r[23]}}, quant_hi_r_r};
    wire signed [39:0] quant_hi_g_ext_w = {{16{quant_hi_g_r[23]}}, quant_hi_g_r};
    wire signed [39:0] quant_hi_b_ext_w = {{16{quant_hi_b_r[23]}}, quant_hi_b_r};
    wire signed [39:0] quant_lo_r_ext_w = $signed({16'd0, quant_lo_r_r});
    wire signed [39:0] quant_lo_g_ext_w = $signed({16'd0, quant_lo_g_r});
    wire signed [39:0] quant_lo_b_ext_w = $signed({16'd0, quant_lo_b_r});
    wire signed [39:0] quant_product_r_w = (quant_hi_r_ext_w <<< 16) + quant_lo_r_ext_w;
    wire signed [39:0] quant_product_g_w = (quant_hi_g_ext_w <<< 16) + quant_lo_g_ext_w;
    wire signed [39:0] quant_product_b_w = (quant_hi_b_ext_w <<< 16) + quant_lo_b_ext_w;

    wire cfg_bad_w = (cfg_src_w_i == 16'd0) ||
                     (cfg_src_h_i == 16'd0) ||
                     (cfg_crop_w_i == 16'd0) ||
                     (cfg_crop_h_i == 16'd0) ||
                     (cfg_resize_w_i == 16'd0) ||
                     (cfg_resize_h_i == 16'd0) ||
                     (cfg_dst_w_i == 16'd0) ||
                     (cfg_dst_h_i == 16'd0) ||
                     (cfg_src_w_i > MAX_SRC_W) ||
                     (({1'b0, cfg_crop_x_i} + {1'b0, cfg_crop_w_i}) > {1'b0, cfg_src_w_i}) ||
                     (({1'b0, cfg_crop_y_i} + {1'b0, cfg_crop_h_i}) > {1'b0, cfg_src_h_i}) ||
                     (({1'b0, cfg_pad_left_i} + {1'b0, cfg_resize_w_i}) > {1'b0, cfg_dst_w_i}) ||
                     (({1'b0, cfg_pad_top_i} + {1'b0, cfg_resize_h_i}) > {1'b0, cfg_dst_h_i});

    always @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            state_r            <= ST_IDLE;
            src_w_r            <= 16'd0;
            src_h_r            <= 16'd0;
            crop_x_r           <= 16'd0;
            crop_y_r           <= 16'd0;
            crop_w_r           <= 16'd0;
            crop_h_r           <= 16'd0;
            resize_w_r         <= 16'd0;
            resize_h_r         <= 16'd0;
            dst_w_r            <= 16'd0;
            dst_h_r            <= 16'd0;
            pad_left_r         <= 16'd0;
            pad_top_r          <= 16'd0;
            step_x_r           <= 32'd0;
            step_y_r           <= 32'd0;
            swap_rb_r          <= 1'b0;
            quant_mul_r        <= 32'sd1;
            quant_shift_r      <= 6'd0;
            zero_point_r       <= 16'sd0;
            quant_identity_r   <= 1'b1;
            pad_pixel_r        <= 24'd0;
            load_x_r           <= 16'd0;
            load_y_r           <= 16'd0;
            loaded_rows_r      <= 17'd0;
            input_complete_r   <= 1'b0;
            dst_x_r            <= 16'd0;
            dst_y_r            <= 16'd0;
            x_phase_r          <= 48'd0;
            y_phase_r          <= 48'd0;
            sample_x0_r        <= 16'd0;
            sample_x1_r        <= 16'd0;
            sample_y0_r        <= 16'd0;
            sample_y1_r        <= 16'd0;
            frac_x_r           <= 16'd0;
            frac_y_r           <= 16'd0;
            p00_r              <= 24'd0;
            p01_r              <= 24'd0;
            p10_r              <= 24'd0;
            p11_r              <= 24'd0;
            h0_r_r             <= 26'd0;
            h1_r_r             <= 26'd0;
            h0_g_r             <= 26'd0;
            h1_g_r             <= 26'd0;
            h0_b_r             <= 26'd0;
            h1_b_r             <= 26'd0;
            wy0_r              <= 17'd0;
            wy1_r              <= 17'd0;
            vert0_r_r          <= 43'd0;
            vert1_r_r          <= 43'd0;
            vert0_g_r          <= 43'd0;
            vert1_g_r          <= 43'd0;
            vert0_b_r          <= 43'd0;
            vert1_b_r          <= 43'd0;
            interp_r_r         <= 8'd0;
            interp_g_r         <= 8'd0;
            interp_b_r         <= 8'd0;
            quant_lo_r_r       <= 24'd0;
            quant_lo_g_r       <= 24'd0;
            quant_lo_b_r       <= 24'd0;
            quant_hi_r_r       <= 24'sd0;
            quant_hi_g_r       <= 24'sd0;
            quant_hi_b_r       <= 24'sd0;
            quant_product_r_r  <= 40'sd0;
            quant_product_g_r  <= 40'sd0;
            quant_product_b_r  <= 40'sd0;
            quant_scaled_r_r   <= 40'sd0;
            quant_scaled_g_r   <= 40'sd0;
            quant_scaled_b_r   <= 40'sd0;
            out_pixel_r        <= 24'd0;
            out_content_r      <= 1'b0;
            status_r           <= STATUS_OK;
            done_valid_o       <= 1'b0;
            done_status_o      <= STATUS_OK;
        end else begin
            done_valid_o <= 1'b0;

            case (state_r)
                ST_IDLE: begin
                    if (cfg_valid_i) begin
                        src_w_r          <= cfg_src_w_i;
                        src_h_r          <= cfg_src_h_i;
                        crop_x_r         <= cfg_crop_x_i;
                        crop_y_r         <= cfg_crop_y_i;
                        crop_w_r         <= cfg_crop_w_i;
                        crop_h_r         <= cfg_crop_h_i;
                        resize_w_r       <= cfg_resize_w_i;
                        resize_h_r       <= cfg_resize_h_i;
                        dst_w_r          <= cfg_dst_w_i;
                        dst_h_r          <= cfg_dst_h_i;
                        pad_left_r       <= cfg_pad_left_i;
                        pad_top_r        <= cfg_pad_top_i;
                        step_x_r         <= cfg_step_x_q16_i;
                        step_y_r         <= cfg_step_y_q16_i;
                        swap_rb_r        <= cfg_swap_rb_i;
                        quant_mul_r      <= cfg_quant_mul_i;
                        quant_shift_r    <= cfg_quant_shift_i;
                        zero_point_r     <= cfg_zero_point_i;
                        quant_identity_r <= (cfg_quant_shift_i <= 6'd30) &&
                                            (cfg_quant_mul_i == (32'sd1 <<< cfg_quant_shift_i));
                        pad_pixel_r      <= cfg_pad_pixel_i;
                        load_x_r         <= 16'd0;
                        load_y_r         <= 16'd0;
                        loaded_rows_r    <= 17'd0;
                        input_complete_r <= 1'b0;
                        dst_x_r          <= 16'd0;
                        dst_y_r          <= 16'd0;
                        x_phase_r        <= 48'd0;
                        y_phase_r        <= 48'd0;
                        status_r         <= cfg_bad_w ? STATUS_BAD_CFG : STATUS_OK;
                        if (cfg_bad_w)
                            state_r <= ST_DONE;
                        else
                            state_r <= ST_PREP;
                    end
                end

                ST_PREP: begin
                    // Capture the current geometry speculatively so row readiness
                    // controls only the state transition, not these register enables.
                    sample_x0_r <= x0_clamped_w;
                    sample_x1_r <= x1_clamped_w;
                    sample_y0_r <= y0_clamped_w;
                    sample_y1_r <= y1_clamped_w;
                    frac_x_r    <= x_frac_clamped_w;
                    frac_y_r    <= y_frac_clamped_w;

                    if (!pixel_is_content_w) begin
                        out_pixel_r   <= pad_pixel_r;
                        out_content_r <= 1'b0;
                        state_r       <= ST_HOLD;
                    end else if (loaded_rows_r <= {1'b0, y1_clamped_w}) begin
                        state_r <= ST_LOAD;
                    end else begin
                        out_content_r <= 1'b1;
                        state_r       <= ST_READ0;
                    end
                end

                ST_LOAD: begin
                    if (s_valid_i) begin
                        if (s_last_i != expected_input_last_w)
                            status_r <= STATUS_STREAM;

                        if (load_x_r == src_w_r - 16'd1) begin
                            load_x_r      <= 16'd0;
                            loaded_rows_r <= loaded_rows_r + 17'd1;
                            if (load_y_r == src_h_r - 16'd1) begin
                                input_complete_r <= 1'b1;
                            end else begin
                                load_y_r <= load_y_r + 16'd1;
                            end
                            state_r <= ST_PREP;
                        end else begin
                            load_x_r <= load_x_r + 16'd1;
                        end
                    end
                end

                ST_READ0: begin
                    state_r <= ST_READ1;
                end

                ST_READ1: begin
                    p00_r <= sample_y0_r[0] ? line_odd_a_w : line_even_a_w;
                    p01_r <= sample_y0_r[0] ? line_odd_b_w : line_even_b_w;
                    p10_r <= sample_y1_r[0] ? line_odd_a_w : line_even_a_w;
                    p11_r <= sample_y1_r[0] ? line_odd_b_w : line_even_b_w;
                    state_r <= ST_CALC;
                end

                ST_CALC: begin
                    h0_r_r <= h0_r_w;
                    h1_r_r <= h1_r_w;
                    h0_g_r <= h0_g_w;
                    h1_g_r <= h1_g_w;
                    h0_b_r <= h0_b_w;
                    h1_b_r <= h1_b_w;
                    wy0_r  <= 17'd65536 - {1'b0,frac_y_r};
                    wy1_r  <= {1'b0,frac_y_r};
                    state_r <= ST_VERT;
                end

                ST_VERT: begin
                    vert0_r_r <= vert0_r_w;
                    vert1_r_r <= vert1_r_w;
                    vert0_g_r <= vert0_g_w;
                    vert1_g_r <= vert1_g_w;
                    vert0_b_r <= vert0_b_w;
                    vert1_b_r <= vert1_b_w;
                    state_r   <= ST_VSUM;
                end

                ST_VSUM: begin
                    interp_r_r <= swap_rb_r ? v_b_w[39:32] : v_r_w[39:32];
                    interp_g_r <= v_g_w[39:32];
                    interp_b_r <= swap_rb_r ? v_r_w[39:32] : v_b_w[39:32];
                    state_r    <= ST_QUANT;
                end

                ST_QUANT: begin
                    if (quant_identity_r) begin
                        out_pixel_r <= {quant_fast_r_w, quant_fast_g_w, quant_fast_b_w};
                        state_r     <= ST_HOLD;
                    end else begin
                        quant_lo_r_r <= quant_lo_r_w;
                        quant_lo_g_r <= quant_lo_g_w;
                        quant_lo_b_r <= quant_lo_b_w;
                        quant_hi_r_r <= quant_hi_r_w;
                        quant_hi_g_r <= quant_hi_g_w;
                        quant_hi_b_r <= quant_hi_b_w;
                        state_r      <= ST_QCOMB;
                    end
                end

                ST_QCOMB: begin
                    quant_product_r_r <= quant_product_r_w;
                    quant_product_g_r <= quant_product_g_w;
                    quant_product_b_r <= quant_product_b_w;
                    state_r           <= ST_QSHIFT;
                end

                ST_QSHIFT: begin
                    quant_scaled_r_r <= quant_shift40(quant_product_r_r, quant_shift_r);
                    quant_scaled_g_r <= quant_shift40(quant_product_g_r, quant_shift_r);
                    quant_scaled_b_r <= quant_shift40(quant_product_b_r, quant_shift_r);
                    state_r          <= ST_QSAT;
                end

                ST_QSAT: begin
                    out_pixel_r <= {quant8_scaled40(quant_scaled_r_r, zero_point_r),
                                    quant8_scaled40(quant_scaled_g_r, zero_point_r),
                                    quant8_scaled40(quant_scaled_b_r, zero_point_r)};
                    state_r     <= ST_HOLD;
                end

                ST_HOLD: begin
                    if (m_ready_i) begin
                        if (out_content_r)
                            x_phase_r <= x_phase_r + {16'd0, step_x_r};

                        if (current_is_last_w) begin
                            if (input_complete_r)
                                state_r <= ST_DONE;
                            else
                                state_r <= ST_DRAIN;
                        end else if (dst_x_r == dst_w_r - 16'd1) begin
                            dst_x_r   <= 16'd0;
                            dst_y_r   <= dst_y_r + 16'd1;
                            x_phase_r <= 48'd0;
                            if (row_is_content_w)
                                y_phase_r <= y_phase_r + {16'd0, step_y_r};
                            state_r <= ST_PREP;
                        end else begin
                            dst_x_r <= dst_x_r + 16'd1;
                            state_r <= ST_PREP;
                        end
                    end
                end

                ST_DRAIN: begin
                    if (s_valid_i) begin
                        if (s_last_i != expected_input_last_w)
                            status_r <= STATUS_STREAM;
                        if (load_x_r == src_w_r - 16'd1) begin
                            load_x_r <= 16'd0;
                            if (load_y_r == src_h_r - 16'd1) begin
                                input_complete_r <= 1'b1;
                                state_r <= ST_DONE;
                            end else begin
                                load_y_r <= load_y_r + 16'd1;
                            end
                        end else begin
                            load_x_r <= load_x_r + 16'd1;
                        end
                    end
                end

                ST_DONE: begin
                    done_valid_o  <= 1'b1;
                    done_status_o <= status_r;
                    state_r       <= ST_IDLE;
                end

                default: begin
                    status_r <= STATUS_STREAM;
                    state_r  <= ST_DONE;
                end
            endcase
        end
    end

endmodule
