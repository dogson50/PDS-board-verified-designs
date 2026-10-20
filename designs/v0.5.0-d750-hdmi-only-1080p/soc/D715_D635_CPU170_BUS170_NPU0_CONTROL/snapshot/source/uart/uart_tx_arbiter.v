`timescale 1ns / 1ps

// 模块名称：competition_uart_tx_arbiter
//
// 主要职责：在应用 CPU 和 UART loader 之间选择唯一的物理 UART TX 发送源，并
// 例化底层 8N1 发送器。loader_owns_i 是静态所有权选择，不做逐字节轮询仲裁。
//
// 握手规则：
// - 只有当前拥有者能看到 ready_o，未拥有者的 ready 固定为 0；
// - loader_owns_i 切换应由上层在协议规定的安全时机完成；
// - idle_o 要求物理发送器空闲且两侧均无待发 valid，用于确认线路完全静止。
module soc_uart_tx_arbiter #(
    parameter integer CLOCK_HZ = 50000000,
    parameter integer BAUD_RATE = 921600
) (
    input  wire       clk,
    input  wire       resetn,
    input  wire       loader_owns_i,
    input  wire       loader_valid_i,
    input  wire [7:0] loader_data_i,
    output wire       loader_ready_o,
    input  wire       cpu_valid_i,
    input  wire [7:0] cpu_data_i,
    output wire       cpu_ready_o,
    output wire       idle_o,
    output wire       tx_o
);
    // 所有权选择同时作用于 valid、data 和 ready 的返回路径。
    wire phy_ready_w;
    wire phy_valid_w = loader_owns_i ? loader_valid_i : cpu_valid_i;
    wire [7:0] phy_data_w = loader_owns_i ? loader_data_i : cpu_data_i;

    assign loader_ready_o = phy_ready_w && loader_owns_i;
    assign cpu_ready_o = phy_ready_w && !loader_owns_i;
    assign idle_o = phy_ready_w && !loader_valid_i && !cpu_valid_i;

    soc_uart_tx_phy #(.CLOCK_HZ(CLOCK_HZ), .BAUD_RATE(BAUD_RATE)) u_tx (
        .clk(clk), .resetn(resetn), .valid_i(phy_valid_w), .data_i(phy_data_w),
        .ready_o(phy_ready_w), .tx_o(tx_o)
    );
endmodule
