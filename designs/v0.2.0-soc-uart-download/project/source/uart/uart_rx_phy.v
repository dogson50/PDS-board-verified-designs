`timescale 1ns / 1ps

// 模块名称：competition_uart_rx
//
// 主要职责：接收标准 8N1 UART 串行数据，输出一拍 valid_o 和对应的 8 位字节；
// 同时检测持续低电平的 UART BREAK，供上层安全地预置 loader 远程入口。
//
// 时序说明：
// - rx_i 是异步输入，先经过两级触发器同步以降低亚稳态传播风险；
// - 检测到下降沿电平后等待半个位周期，在起始位中心再次确认低电平；
// - 随后每隔 DIVISOR 个主时钟在各数据位中心采样，最低位先到；
// - 停止位为低时仍输出收到的数据，同时给出一拍 framing_error_o；
// - valid_o/framing_error_o 均为单周期脉冲，接收端不能施加背压。
// - RX 连续保持低电平达到 BREAK_BITS 个位周期时，break_o 仅脉冲一拍；线路恢复
//   高电平以前不会重复报告，因此 BREAK 不会被误计为多个入口请求。
//
// CLOCK_HZ/BAUD_RATE 使用整数分频，参数组合应保证量化误差在通信容限内。
module soc_uart_rx_phy #(
    parameter integer CLOCK_HZ = 50000000,
    parameter integer BAUD_RATE = 921600,
    parameter integer BREAK_BITS = 12
) (
    input  wire       clk,
    input  wire       resetn,
    input  wire       rx_i,
    output reg        valid_o,
    output reg  [7:0] data_o,
    output reg        framing_error_o,
    output reg        break_o
);
    localparam integer DIVISOR = CLOCK_HZ / BAUD_RATE;
    localparam integer BREAK_CYCLES = DIVISOR * BREAK_BITS;
    localparam integer BREAK_COUNT_W = (BREAK_CYCLES <= 2) ?
                                       1 : $clog2(BREAK_CYCLES);
    localparam [1:0] ST_IDLE=2'd0, ST_START=2'd1, ST_DATA=2'd2, ST_STOP=2'd3;
    reg rx_meta_r, rx_sync_r;
    reg [1:0] state_r;
    reg [15:0] count_r;
    reg [2:0] bit_index_r;
    reg [7:0] shift_r;
    reg [BREAK_COUNT_W-1:0] break_count_r;
    reg break_reported_r;

    // 异步串口输入同步链；综合工具会将其识别为 CDC 同步器结构。
    always @(posedge clk) begin
        if (!resetn) begin
            rx_meta_r <= 1'b1;
            rx_sync_r <= 1'b1;
        end else begin
            rx_meta_r <= rx_i;
            rx_sync_r <= rx_meta_r;
        end
    end

    // BREAK 是 UART 的带外条件：线路连续低电平的时间超过一帧，不能由任何合法
    // 8N1 字节产生。计满后锁住 break_reported_r，直到线路重新回到空闲高电平。
    always @(posedge clk) begin
        if (!resetn) begin
            break_count_r <= {BREAK_COUNT_W{1'b0}};
            break_reported_r <= 1'b0;
            break_o <= 1'b0;
        end else begin
            break_o <= 1'b0;
            if (rx_sync_r) begin
                break_count_r <= {BREAK_COUNT_W{1'b0}};
                break_reported_r <= 1'b0;
            end else if (!break_reported_r) begin
                if (break_count_r >= BREAK_CYCLES-1) begin
                    break_count_r <= break_count_r;
                    break_reported_r <= 1'b1;
                    break_o <= 1'b1;
                end else begin
                    break_count_r <= break_count_r + 1'b1;
                end
            end
        end
    end

    // 8N1 接收状态机：空闲、起始位确认、8 个数据位、停止位。
    always @(posedge clk) begin
        if (!resetn) begin
            state_r <= ST_IDLE;
            count_r <= 16'd0;
            bit_index_r <= 3'd0;
            shift_r <= 8'd0;
            valid_o <= 1'b0;
            data_o <= 8'd0;
            framing_error_o <= 1'b0;
        end else begin
            valid_o <= 1'b0;
            framing_error_o <= 1'b0;
            case (state_r)
                ST_IDLE: if (!rx_sync_r) begin
                    count_r <= (DIVISOR/2) - 1;
                    state_r <= ST_START;
                end
                ST_START: if (count_r != 0) count_r <= count_r - 1'b1;
                    else if (!rx_sync_r) begin
                        count_r <= DIVISOR - 1;
                        bit_index_r <= 3'd0;
                        state_r <= ST_DATA;
                    end else state_r <= ST_IDLE;
                ST_DATA: if (count_r != 0) count_r <= count_r - 1'b1;
                    else begin
                        shift_r[bit_index_r] <= rx_sync_r;
                        count_r <= DIVISOR - 1;
                        if (bit_index_r == 3'd7)
                            state_r <= ST_STOP;
                        else
                            bit_index_r <= bit_index_r + 1'b1;
                    end
                ST_STOP: if (count_r != 0) count_r <= count_r - 1'b1;
                    else begin
                        data_o <= shift_r;
                        valid_o <= 1'b1;
                        framing_error_o <= !rx_sync_r;
                        state_r <= ST_IDLE;
                    end
                default: state_r <= ST_IDLE;
            endcase
        end
    end
endmodule
