`timescale 1ns / 1ps

// 模块名称：competition_axi_uart
//
// 主要职责：实现软件可见的 AXI4-Lite UART 寄存器和单字节收发缓冲。串并转换、
// 波特率产生以及 loader/CPU 的发送仲裁由其他模块负责。
//
// 寄存器映射（相对于 0x4000_1000）：
// - 0x000 TXDATA（写）：写低 8 位启动发送；发送缓冲忙时写事务等待；
// - 0x004 STATUS（读）：bit0=TX 可接收，bit1=RX 缓冲区有数据；
// - 0x008 RXDATA（读）：返回接收字节，并清除 RX full 标志；
// - 其他访问返回 0/OKAY。
//
// 中断说明：
// - rx_irq_o 是 RX 缓冲非空的电平信号，映射到 PicoRV32 IRQ3；
// - CPU 读取 0x008 后 rx_full_r 清零，中断随之撤销；
// - 本模块本身不判断 loader，SoC 顶层负责在 BREAK 预置窗口和 loader 会话期间屏蔽。
//
// loader 切换说明：
// - tx_block_i 置位时丢弃应用尚未发出的日志字节，但仍完成 AXI 写响应，避免 CPU
//   因 UART 背压无法进入静止状态；
// - rx_flush_i 清空应用接收缓冲，防止 loader 协议字节残留给运行中的固件；
// - RX 只有一个字节缓存，满时新字节会被忽略，软件应及时轮询读取。
module soc_uart_axi (
    input wire clk, input wire resetn,
    input wire [31:0] s_awaddr, input wire s_awvalid, output wire s_awready,
    input wire [31:0] s_wdata, input wire [3:0] s_wstrb,
    input wire s_wvalid, output wire s_wready,
    output wire [1:0] s_bresp, output wire s_bvalid, input wire s_bready,
    input wire [31:0] s_araddr, input wire s_arvalid, output wire s_arready,
    output wire [31:0] s_rdata, output wire [1:0] s_rresp,
    output wire s_rvalid, input wire s_rready,
    output reg tx_valid_o, output reg [7:0] tx_data_o, input wire tx_ready_i,
    input wire tx_block_i,
    input wire rx_flush_i,
    input wire rx_valid_i, input wire [7:0] rx_data_i,
    output wire rx_irq_o
);
    reg [31:0] awaddr_r, wdata_r, rdata_r;
    reg [3:0] wstrb_r;
    reg aw_hold_r, w_hold_r, bvalid_r, rvalid_r;
    reg rx_full_r;
    reg [7:0] rx_buffer_r;

    // Hold both write channels closed until the previous B response has been
    // accepted; otherwise a fast CPU can overwrite the saved AW/W pair.
    assign s_awready=!aw_hold_r && !bvalid_r;
    assign s_wready=!w_hold_r && !bvalid_r;
    assign s_bresp=2'b00; assign s_bvalid=bvalid_r;
    assign s_arready=!rvalid_r && !bvalid_r; assign s_rdata=rdata_r;
    assign s_rresp=2'b00; assign s_rvalid=rvalid_r;
    // RX 缓冲非空即产生电平型中断；CPU 读取 RXDATA 后 rx_full_r 清零。
    // SoC 顶层还会在 BREAK+PING 握手及 loader 会话期间屏蔽，避免协议字节触发应用 IRQ。
    assign rx_irq_o = rx_full_r;

    always @(posedge clk) begin
        if(!resetn) begin
            aw_hold_r<=0; w_hold_r<=0; bvalid_r<=0; rvalid_r<=0;
            tx_valid_o<=0; tx_data_o<=0; awaddr_r<=0; wdata_r<=0;
            wstrb_r<=0; rdata_r<=0; rx_full_r<=0; rx_buffer_r<=0;
        end else begin
            // loader 请求接管时丢弃排队/新产生的应用日志，同时让 AXI 写正常结束，
            // 使 CPU 总线能够尽快静止并安全复位。
            if (tx_block_i) tx_valid_o <= 1'b0;
            else if (tx_valid_o && tx_ready_i) tx_valid_o <= 1'b0;
            if (rx_flush_i) begin
                rx_full_r <= 1'b0;
            end else if (rx_valid_i && !rx_full_r) begin
                rx_buffer_r <= rx_data_i;
                rx_full_r <= 1'b1;
            end
            if(s_awvalid&&s_awready) begin awaddr_r<=s_awaddr;aw_hold_r<=1;end
            if(s_wvalid&&s_wready) begin wdata_r<=s_wdata;wstrb_r<=s_wstrb;w_hold_r<=1;end
            if(aw_hold_r&&w_hold_r&&!bvalid_r) begin
                if (awaddr_r[11:0]!=12'h000 || !wstrb_r[0] || tx_block_i || !tx_valid_o) begin
                    if(awaddr_r[11:0]==12'h000 && wstrb_r[0] && !tx_block_i) begin
                        tx_data_o<=wdata_r[7:0]; tx_valid_o<=1'b1;
                    end
                    aw_hold_r<=0; w_hold_r<=0; bvalid_r<=1;
                end
            end
            if(bvalid_r&&s_bready)bvalid_r<=0;
            if(s_arvalid&&s_arready) begin
                case (s_araddr[11:0])
                    12'h004: rdata_r<={30'd0,rx_full_r,tx_ready_i};
                    12'h008: begin rdata_r<={24'd0,rx_buffer_r}; rx_full_r<=1'b0; end
                    default: rdata_r<=32'd0;
                endcase
                rvalid_r<=1;
            end
            if(rvalid_r&&s_rready)rvalid_r<=0;
        end
    end
endmodule
