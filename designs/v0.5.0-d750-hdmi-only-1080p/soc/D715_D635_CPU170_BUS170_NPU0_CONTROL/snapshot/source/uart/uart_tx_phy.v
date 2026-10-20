`timescale 1ns / 1ps

// 模块名称：competition_uart_tx
//
// 主要职责：将 valid_i/data_i 提交的字节转换为标准 8N1 UART 串行波形。
// 数据帧顺序为 1 个低电平起始位、8 个数据位（LSB first）和 1 个高电平停止位。
//
// 握手与时序：
// - ready_o=1 表示发送器空闲；仅在 valid_i 与 ready_o 同时为 1 时锁存数据；
// - 忙期间不接受新字节，每一位保持 DIVISOR 个主时钟周期；
// - 空闲线路保持高电平；完成停止位后 ready_o 再次拉高；
// - CLOCK_HZ/BAUD_RATE 为整数分频，需确保波特率误差满足对端容限。
module soc_uart_tx_phy #(
    parameter integer CLOCK_HZ = 50000000,
    parameter integer BAUD_RATE = 115200
) (
    input  wire       clk,
    input  wire       resetn,
    input  wire       valid_i,
    input  wire [7:0] data_i,
    output wire       ready_o,
    output wire       tx_o
);
    localparam integer DIVISOR = CLOCK_HZ / BAUD_RATE;
    reg [15:0] baud_count_r;
    reg [3:0] bit_count_r;
    reg [9:0] shift_r;
    reg busy_r;

    assign ready_o = !busy_r;
    assign tx_o = busy_r ? shift_r[0] : 1'b1;

    always @(posedge clk) begin
        if (!resetn) begin
            baud_count_r <= 16'd0;
            bit_count_r <= 4'd0;
            shift_r <= 10'h3ff;
            busy_r <= 1'b0;
        end else if (!busy_r) begin
            if (valid_i) begin
                // 移位寄存器最低位直接驱动 TX，因此按“停止位、数据、起始位”装载。
                shift_r <= {1'b1, data_i, 1'b0};
                baud_count_r <= DIVISOR - 1;
                bit_count_r <= 4'd0;
                busy_r <= 1'b1;
            end
        end else if (baud_count_r != 0) begin
            baud_count_r <= baud_count_r - 1'b1;
        end else if (bit_count_r == 4'd9) begin
            busy_r <= 1'b0;
        end else begin
            shift_r <= {1'b1, shift_r[9:1]};
            bit_count_r <= bit_count_r + 1'b1;
            baud_count_r <= DIVISOR - 1;
        end
    end
endmodule
