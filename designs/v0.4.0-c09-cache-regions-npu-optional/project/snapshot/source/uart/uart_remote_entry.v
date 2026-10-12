`timescale 1ns / 1ps

// 模块名称：competition_uart_remote_entry
//
// 主要职责：在应用 CPU 仍拥有 UART 时实现“BREAK + PING”双重确认入口。UART
// BREAK 先打开一个有限时间的预置窗口，只有窗口内完整且 CRC 正确的 loader PING
// 才会产生远程进入请求。普通 8N1 数据即使包含 55 AA 5A A5 或完整 PING，也不会
// 在没有 BREAK 的情况下停止 CPU。
// 固定匹配字节如下：
//
//   55 aa 5a a5 04 00 00 00 00 00 00 00 00 a2 45 e5 bb
//
// 预置、匹配与容错说明：
// - break_i 脉冲打开 ARM_TIMEOUT_CYCLES 长的预置窗口；
// - 完整匹配后 request_o 仅拉高一个时钟周期；
// - 任一字节错误、UART 帧错误或字节间超时都会放弃当前匹配；
// - 不匹配字节若恰为 0x55，可立即作为下一帧同步头的首字节，减少重同步延迟；
// - enable_i=0 时清空进度，保证 loader 已拥有 UART 时不重复触发。
// - suppress_app_rx_o 只在 BREAK 已明确预置的窗口内有效；正常模式下包括 0x55 在内
//   的所有合法字节都透明送给应用 UART，不再因部分 PING 匹配而丢字节。
module soc_uart_remote_entry #(
    parameter integer INTERBYTE_TIMEOUT_CYCLES = 500000,
    parameter integer ARM_TIMEOUT_CYCLES = 5000000
) (
    input  wire       clk,
    input  wire       resetn,
    input  wire       enable_i,
    input  wire       break_i,
    input  wire       rx_valid_i,
    input  wire [7:0] rx_data_i,
    input  wire       rx_error_i,
    output reg        request_o,
    output wire       suppress_app_rx_o
);
    localparam [4:0] LAST_INDEX = 5'd16;
    localparam integer TIMEOUT_W = (INTERBYTE_TIMEOUT_CYCLES <= 2) ?
                                   1 : $clog2(INTERBYTE_TIMEOUT_CYCLES);
    localparam integer ARM_TIMEOUT_W = (ARM_TIMEOUT_CYCLES <= 2) ?
                                       1 : $clog2(ARM_TIMEOUT_CYCLES);
    reg armed_r;
    reg [4:0] index_r;
    reg [TIMEOUT_W-1:0] timeout_count_r;
    reg [ARM_TIMEOUT_W-1:0] arm_timeout_count_r;

    // BREAK 是上位机主动申请下载的带外标志。预置窗口内暂停应用 RX/IRQ，保证紧随
    // BREAK 的 PING 只由入口检测器消费；没有 BREAK 时本模块完全不影响应用数据流。
    assign suppress_app_rx_o = enable_i && (armed_r || break_i);

    // 直接匹配预先计算好 CRC32 的 17 字节 PING 帧，逻辑固定且时序路径短。
    function [7:0] expected_byte;
        input [4:0] index_i;
        begin
            case (index_i)
                5'd0:  expected_byte = 8'h55;
                5'd1:  expected_byte = 8'haa;
                5'd2:  expected_byte = 8'h5a;
                5'd3:  expected_byte = 8'ha5;
                5'd4:  expected_byte = 8'h04; // PING
                5'd5:  expected_byte = 8'h00; // address[7:0]
                5'd6:  expected_byte = 8'h00;
                5'd7:  expected_byte = 8'h00;
                5'd8:  expected_byte = 8'h00;
                5'd9:  expected_byte = 8'h00; // length[7:0]
                5'd10: expected_byte = 8'h00;
                5'd11: expected_byte = 8'h00;
                5'd12: expected_byte = 8'h00;
                5'd13: expected_byte = 8'ha2; // CRC32 0xbbe545a2, LE
                5'd14: expected_byte = 8'h45;
                5'd15: expected_byte = 8'he5;
                5'd16: expected_byte = 8'hbb;
                default: expected_byte = 8'h00;
            endcase
        end
    endfunction

    always @(posedge clk) begin
        if (!resetn) begin
            armed_r <= 1'b0;
            index_r <= 5'd0;
            timeout_count_r <= {TIMEOUT_W{1'b0}};
            arm_timeout_count_r <= {ARM_TIMEOUT_W{1'b0}};
            request_o <= 1'b0;
        end else begin
            request_o <= 1'b0;
            if (!enable_i) begin
                armed_r <= 1'b0;
                index_r <= 5'd0;
                timeout_count_r <= {TIMEOUT_W{1'b0}};
                arm_timeout_count_r <= {ARM_TIMEOUT_W{1'b0}};
            end else if (break_i) begin
                // 每个新 BREAK 都重新开始一个完整预置窗口和 PING 匹配过程。
                armed_r <= 1'b1;
                index_r <= 5'd0;
                timeout_count_r <= {TIMEOUT_W{1'b0}};
                arm_timeout_count_r <= {ARM_TIMEOUT_W{1'b0}};
            end else if (armed_r) begin
                if (arm_timeout_count_r >= ARM_TIMEOUT_CYCLES-1) begin
                    armed_r <= 1'b0;
                    index_r <= 5'd0;
                    timeout_count_r <= {TIMEOUT_W{1'b0}};
                    arm_timeout_count_r <= {ARM_TIMEOUT_W{1'b0}};
                end else begin
                    arm_timeout_count_r <= arm_timeout_count_r + 1'b1;
                    if (rx_valid_i) begin
                        timeout_count_r <= {TIMEOUT_W{1'b0}};
                        if (rx_error_i) begin
                            // BREAK 尾部可能形成坏停止位；保持预置，只重置 PING 进度。
                            index_r <= 5'd0;
                        end else if (rx_data_i == expected_byte(index_r)) begin
                            if (index_r == LAST_INDEX) begin
                                armed_r <= 1'b0;
                                index_r <= 5'd0;
                                request_o <= 1'b1;
                            end else begin
                                index_r <= index_r + 1'b1;
                            end
                        end else if (rx_data_i == 8'h55) begin
                            // 当前错误字节也可能是下一帧的第一个同步字节。
                            index_r <= 5'd1;
                        end else begin
                            index_r <= 5'd0;
                        end
                    end else if (index_r != 0) begin
                        if (timeout_count_r >= INTERBYTE_TIMEOUT_CYCLES-1) begin
                            index_r <= 5'd0;
                            timeout_count_r <= {TIMEOUT_W{1'b0}};
                        end else begin
                            timeout_count_r <= timeout_count_r + 1'b1;
                        end
                    end else begin
                        timeout_count_r <= {TIMEOUT_W{1'b0}};
                    end
                end
            end else begin
                // 未经 BREAK 预置时不检查 PING，普通数据对应用 UART 完全透明。
                index_r <= 5'd0;
                timeout_count_r <= {TIMEOUT_W{1'b0}};
                arm_timeout_count_r <= {ARM_TIMEOUT_W{1'b0}};
            end
        end
    end
endmodule
