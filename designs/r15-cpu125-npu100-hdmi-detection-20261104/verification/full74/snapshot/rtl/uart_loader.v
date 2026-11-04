`timescale 1ns / 1ps

// 模块名称：competition_uart_loader（UART 程序下载器）
//
// 模块定位：
// 本模块既是 UART 下载协议解析器，也是 CPU 运行/暂停与 BRAM B 口写入的协调器。
// 它只在 loader 会话有效时消费 UART 接收字节，并通过 UART TX 返回 ACK/NAK；串并
// 转换由 competition_uart_rx/tx 完成，TX 所有权选择由 competition_uart_tx_arbiter
// 完成，本模块不直接驱动物理 UART 引脚。
//
// 会话与所有权流程：
// 1. 上电时 boot_hold_i=1 可直接保持 CPU 复位，loader 立即进入会话；
// 2. CPU 正在运行时，entry_request_i（按键或已通过 BREAK 预置的远程 PING）请求进入；
// 3. 先等待 cpu_bus_idle_i，确保 CPU 的 BRAM/MMIO/AXI 事务以及 UART 发送都已结束；
// 4. 再拉低 cpu_run_o 停止 CPU。SoC 顶层据此将 UART TX 和 BRAM B 口的使用权交给
//    loader，避免应用日志或取指与下载协议/程序写入交叉；
// 5. RUN 命令的 ACK 被 TX 发送器接受后，才重新拉高 cpu_run_o 并退出会话，将 UART
//    所有权归还应用 CPU。
//
// 单帧处理流程：
//   搜索同步头 -> 接收 CMD/ADDR/LEN -> 接收 payload 到 staging_mem -> 接收 CRC32
//       -> 校验 UART 错误、CRC、命令、地址和长度 -> 提交 BRAM 或返回 NAK。
//
// 原子写入保证：
// WRITE 的 payload 先完整写入片上分布式暂存 RAM，且不触碰真正程序 BRAM；仅当整帧
// CRC、地址范围、最大长度和“CPU 已停止”条件全部满足时，才在 ST_COMMIT 中逐字节提交
// 到 BRAM B 口。因此传输中断、噪声、CRC 错误或非法地址不会留下“只写了一半”的程序。
// 每个提交周期根据目标字节地址产生正确的 4 位字节写选通，故支持非 4 字节对齐下载。
//
// 命令规则：
// - WRITE：允许非零 LEN，地址和整个写入区间必须位于 128 KiB 本地 BRAM；
// - PING、HALT、RUN：均要求 ADDR=0 且 LEN=0；
// - HALT/运行期进入：均须等待 cpu_bus_idle_i 后才实际停止 CPU；
// - 所有命令都会以 ACK（成功）或 NAK（失败）结束，tx_valid_o 保持到 tx_ready_i 握手；
// - 帧解析期间若相邻字节超时、UART 停止位错误或字段非法，则丢弃当前帧并重新找同步头。
//
// 帧格式（多字节字段均为低字节在前）：
//   55 AA 5A A5 | CMD | ADDR[31:0] | LEN[31:0] | PAYLOAD | CRC32[31:0]
// CRC 覆盖 CMD、ADDR、LEN 和 PAYLOAD，初值为 FFFF_FFFF，发送值为最终取反值。
module soc_uart_loader #(
    // 从开始解析一帧到相邻接收字节之间允许等待的最大时钟周期数
    parameter integer FRAME_TIMEOUT_CYCLES = 5000000,
    // 单个 WRITE 帧允许携带的最大数据量，同时也是暂存 RAM 的深度
    parameter integer MAX_PAYLOAD_BYTES = 1024,
    // Current SoC Boot SRAM is a 64 KiB byte-addressed window.  The loader
    // writes this port directly only while the CPU is held in reset.
    parameter integer LOCAL_ADDR_WIDTH = 16,
    parameter [31:0] LOCAL_LIMIT_ADDR = 32'h0001_0000
) (
    input  wire        clk,              // 系统时钟
    input  wire        resetn,           // 低有效同步复位
    input  wire        boot_hold_i,      // 上电时保持在 loader、暂不运行 CPU
    input  wire        entry_request_i,  // 运行期间请求进入 loader（按键或远程请求）
    input  wire        entry_ack_i,      // 进入 loader 后是否需要主动返回 ACK
    input  wire        cpu_bus_idle_i,   // CPU 侧总线已无未完成事务，可安全暂停
    input  wire        rx_valid_i,       // 接收到一个有效 UART 字节
    input  wire [7:0]  rx_data_i,        // UART 接收字节
    input  wire        rx_error_i,       // 当前 UART 字节存在帧错误
    output reg         tx_valid_o,       // loader 响应字节有效
    output reg  [7:0]  tx_data_o,        // loader 响应字节（ACK/NAK）
    input  wire        tx_ready_i,       // UART 发送通路已接受响应字节
    output reg         loader_en_o,      // 本地 BRAM 的 loader 端口使能
    output reg  [3:0]  loader_we_o,      // BRAM 字节写选通
    output reg  [LOCAL_ADDR_WIDTH-3:0] loader_addr_o, // BRAM 32-bit word address
    output reg  [31:0] loader_wdata_o,   // BRAM 写数据
    input  wire        loader_ready_i,    // 下游 AXI 单拍写适配器可接收本次提交
    input  wire        loader_error_i,    // 下游 AXI B 响应失败
    output reg         quiesce_request_o, // pulse: validated HALT or accepted entry
    output reg         run_request_o,     // pulse: RUN ACK accepted by UART
    output reg         cpu_run_o,        // 1：CPU 运行；0：CPU 保持停止/复位
    output wire        loader_active_o,  // loader 当前拥有 UART/下载会话
    output reg  [31:0] bytes_written_o,  // 复位后成功提交到 BRAM 的累计字节数
    output reg  [7:0]  last_status_o     // 最近一次返回的 ACK/NAK
);
    // 命令码：写内存、运行 CPU、暂停 CPU、在线探测
    localparam [7:0] CMD_WRITE=8'h01, CMD_RUN=8'h02,
                     CMD_HALT=8'h03, CMD_PING=8'h04;
    localparam [7:0] RESP_ACK=8'h79, RESP_NAK=8'h1f;

    // 协议状态：
    // ST_SYNC/CMD/ADDR/LEN/PAYLOAD/CRC：依次解析并校验输入帧；
    // ST_COMMIT_PREP：提前初始化窄位宽提交计数器，切断 CRC 到 BRAM 的长组合路径；
    // ST_COMMIT：CRC 通过后逐字节写 BRAM；
    // ST_HALT_WAIT/ST_ENTER_WAIT：等待 CPU 总线和 UART TX 完全空闲后停机；
    // ST_RESP：保持 ACK/NAK，直到物理发送器接受。
    localparam [3:0] ST_SYNC=0, ST_CMD=1, ST_ADDR=2, ST_LEN=3,
                     ST_PAYLOAD=4, ST_CRC=5, ST_COMMIT=6,
                     ST_HALT_WAIT=7, ST_RESP=8, ST_ENTER_WAIT=9,
                     ST_COMMIT_PREP=10;

    reg [3:0] state_r;
    reg [2:0] sync_index_r;   // 已匹配的同步头字节数
    reg [1:0] field_index_r;  // 32 位字段内的字节序号 0~3
    reg [7:0] cmd_r;
    reg [31:0] address_r, length_r;
    // Same byte-record boundary as length_r; preserve literal full equality.
    reg length_zero_r;
    reg [31:0] crc_r, received_crc_r;
    localparam integer PAYLOAD_ADDR_W = (MAX_PAYLOAD_BYTES <= 2) ? 1 : $clog2(MAX_PAYLOAD_BYTES);
    localparam integer TIMEOUT_W = (FRAME_TIMEOUT_CYCLES <= 2) ? 1 : $clog2(FRAME_TIMEOUT_CYCLES);

    // payload/commit 计数器只需覆盖暂存 RAM 深度，使用窄位宽可避免在 200 MHz 的
    // ST_COMMIT 状态形成 32 位递增和比较长路径；最后一字节判断也提前寄存。
    reg [PAYLOAD_ADDR_W-1:0] payload_index_r, payload_last_index_r;
    reg [PAYLOAD_ADDR_W-1:0] commit_index_r, commit_last_index_r;
    reg commit_is_last_r;
    // A loader commit uses a normal valid/ready handshake with the AXI write
    // adapter.  `loader_en_o` is the request-valid bit; once the adapter
    // accepts it, `commit_wait_r` keeps the byte outstanding until the
    // adapter has completed the AXI write and returned to its idle/ready
    // state.  The old implementation treated `loader_ready_i` as an
    // immediate write strobe, which allowed the loader to advance the byte
    // index before the adapter had sampled `loader_en_o`.
    reg commit_wait_r;

    reg frame_error_r, session_active_r, run_after_response_r, entry_seen_r;
    reg write_range_valid_r;
    reg entry_ack_pending_r;
    reg [TIMEOUT_W-1:0] timeout_count_r;
    // TIMEOUT_W uses clog2(T), including power-of-two terminal values.
    // Counter arithmetic wraps at exactly TIMEOUT_W bits. Preserve the
    // original next comparison for all integer settings and X/Z counters.
    reg timeout_expired_r;
    wire timeout_next_expired_w =
        ((FRAME_TIMEOUT_CYCLES == 1) ? 1'b1 :
         ((timeout_count_r >= FRAME_TIMEOUT_CYCLES-2) && !(&timeout_count_r))) ^
        ((^timeout_count_r) ^ (^timeout_count_r));
    // WRITE 帧先存入暂存 RAM；只有整帧正确后才写入真正的程序 BRAM
    (* ram_style="distributed" *) reg [7:0] staging_mem [0:MAX_PAYLOAD_BYTES-1];

    // 反射形式 CRC-32（多项式 0xEDB88320），每次吸收一个 UART 字节
    function [31:0] crc32_byte;
        input [31:0] crc_i; input [7:0] data_i;
        integer bit_i; reg [31:0] c;
        begin
            c=crc_i^data_i;
            for(bit_i=0;bit_i<8;bit_i=bit_i+1)
                c=c[0]?((c>>1)^32'hedb8_8320):(c>>1);
            crc32_byte=c;
        end
    endfunction

    // commit_index_r 是字节偏移；BRAM 接口则使用“字地址 + 4 位字节选通”
    wire [31:0] commit_addr_w=address_r+commit_index_r;
    // ST_LEN 最后一个字节到达时使用的完整长度值。
    wire [31:0] received_length_w={rx_data_i,length_r[23:0]};
    // 仅协议解析阶段需要进行帧间超时计数
    wire parsing_w=(state_r>=ST_CMD)&&(state_r<=ST_CRC);
    assign loader_active_o=session_active_r;

    always @(posedge clk) begin
        if(!resetn) begin
            state_r<=ST_SYNC;sync_index_r<=0;field_index_r<=0;cmd_r<=0;
            address_r<=0;length_r<=0;length_zero_r<=1;payload_index_r<=0;payload_last_index_r<=0;
            commit_index_r<=0;commit_last_index_r<=0;commit_is_last_r<=0;commit_wait_r<=0;write_range_valid_r<=0;
            crc_r<=32'hffff_ffff;received_crc_r<=0;frame_error_r<=0;
            session_active_r<=boot_hold_i;run_after_response_r<=0;entry_seen_r<=boot_hold_i;timeout_count_r<=0;timeout_expired_r<=({TIMEOUT_W{1'b0}} >= FRAME_TIMEOUT_CYCLES-1);
            entry_ack_pending_r<=0;
            tx_valid_o<=0;tx_data_o<=RESP_NAK;loader_en_o<=0;loader_we_o<=0;
            loader_addr_o<=0;loader_wdata_o<=0;cpu_run_o<=!boot_hold_i;
            bytes_written_o<=0;last_status_o<=0;
            quiesce_request_o<=0;run_request_o<=0;
        end else begin
            quiesce_request_o<=0;run_request_o<=0;
            // Outside ST_COMMIT no loader request is pending.  During
            // ST_COMMIT the valid bit is managed explicitly below and is
            // held high until `loader_ready_i` acknowledges the request.
            if (state_r != ST_COMMIT) begin
                loader_en_o<=0;
                loader_we_o<=0;
            end

            // 独立记录运行时进入请求的边沿。一次会话期间若按键再次按下，必须先释放，
            // 才能在 RUN 退出会话后触发下一次进入，避免持续电平反复进入 loader。
            if(!entry_request_i)entry_seen_r<=0;
            else if(!entry_seen_r)begin
                entry_seen_r<=1;
                if(!session_active_r)begin
                    quiesce_request_o<=1;
                    session_active_r<=1;run_after_response_r<=0;
                    entry_ack_pending_r<=entry_ack_i;
                    state_r<=ST_ENTER_WAIT;sync_index_r<=0;
                end
            end

            // 帧解析途中长时间收不到下一字节，则丢弃残帧并返回同步头搜索状态
            if(parsing_w) begin
                if(rx_valid_i) begin timeout_count_r<=0;timeout_expired_r<=({TIMEOUT_W{1'b0}} >= FRAME_TIMEOUT_CYCLES-1);end
                else if(timeout_expired_r) begin
                    state_r<=ST_SYNC;sync_index_r<=0;timeout_count_r<=0;timeout_expired_r<=({TIMEOUT_W{1'b0}} >= FRAME_TIMEOUT_CYCLES-1);
                    frame_error_r<=1;
                end else begin timeout_count_r<=timeout_count_r+1'b1;timeout_expired_r<=timeout_next_expired_w;end
            end else begin timeout_count_r<=0;timeout_expired_r<=({TIMEOUT_W{1'b0}} >= FRAME_TIMEOUT_CYCLES-1);end

            // 把 CRC 判定和提交计数器初始化隔开一拍，缩短 200 MHz 控制路径。
            if(state_r==ST_COMMIT_PREP) begin
                commit_index_r<=0;
                commit_last_index_r<=length_r[PAYLOAD_ADDR_W-1:0]-1'b1;
                commit_is_last_r<=(length_r==1);
                commit_wait_r<=0;
                loader_en_o<=0;
                loader_we_o<=0;
                state_r<=ST_COMMIT;
            end

            // CRC 已通过后，把暂存数据逐字节写入 BRAM；支持非 4 字节对齐地址。
            // The request payload remains stable for as many cycles as the
            // downstream adapter keeps READY low.  A byte is counted as
            // written only after the adapter has accepted it and returned to
            // READY, so a B-channel error cannot be hidden by an early ACK.
            if(state_r==ST_COMMIT) begin
                if (loader_error_i && commit_wait_r) begin
                    loader_en_o<=0;
                    loader_we_o<=0;
                    commit_wait_r<=0;
                    tx_data_o<=RESP_NAK;last_status_o<=RESP_NAK;tx_valid_o<=1;
                    state_r<=ST_RESP;
                end else if (loader_en_o) begin
                    // Valid is held until the adapter accepts this exact
                    // address/data/strobe tuple.
                    if (loader_ready_i) begin
                        loader_en_o<=0;
                        commit_wait_r<=1;
                    end
                end else if (commit_wait_r) begin
                    // The adapter is completing its AW/W/B transaction.
                    // READY goes high again only after the write response.
                    if (loader_ready_i) begin
                        commit_wait_r<=0;
                        bytes_written_o<=bytes_written_o+1'b1;
                        if(commit_is_last_r) begin
                            loader_we_o<=0;
                            tx_data_o<=RESP_ACK;last_status_o<=RESP_ACK;tx_valid_o<=1;
                            state_r<=ST_RESP;
                        end else begin
                            commit_is_last_r<=((commit_index_r+1'b1)==commit_last_index_r);
                            commit_index_r<=commit_index_r+1'b1;
                        end
                    end
                end else begin
                    // Present the next byte.  Do not advance the index until
                    // its adapter transaction has completed successfully.
                    loader_en_o<=1;
                    loader_we_o<=4'b0001<<commit_addr_w[1:0];
                    loader_addr_o<=commit_addr_w[LOCAL_ADDR_WIDTH-1:2];
                    // Only the selected WSTRB byte is committed downstream.
                    loader_wdata_o<={4{staging_mem[commit_index_r[PAYLOAD_ADDR_W-1:0]]}};
                end
            end

            // HALT 命令必须等 CPU 当前总线事务结束后才真正停止 CPU
            if(state_r==ST_HALT_WAIT && cpu_bus_idle_i) begin
                cpu_run_o<=0;tx_data_o<=RESP_ACK;last_status_o<=RESP_ACK;
                tx_valid_o<=1;state_r<=ST_RESP;
            end

            // 运行时进入 loader 同样先等待总线空闲，防止在事务中途停住 CPU
            if(state_r==ST_ENTER_WAIT && cpu_bus_idle_i) begin
                cpu_run_o<=0;sync_index_r<=0;
                if(entry_ack_pending_r) begin
                    tx_data_o<=RESP_ACK;last_status_o<=RESP_ACK;
                    tx_valid_o<=1;state_r<=ST_RESP;
                    entry_ack_pending_r<=0;
                end else begin
                    state_r<=ST_SYNC;
                end
            end

            // ACK/NAK 被发送通路接受后结束本帧；RUN 在 ACK 发出后才释放 CPU
            if(state_r==ST_RESP && tx_valid_o && tx_ready_i) begin
                tx_valid_o<=0;state_r<=ST_SYNC;sync_index_r<=0;
                if(run_after_response_r) begin
                    run_request_o<=1;
                    cpu_run_o<=1;session_active_r<=0;run_after_response_r<=0;
                end
            end

            // 进入 loader 是一个“先静止 CPU”的过程。在 CPU 总线空闲且 CPU 已停止前，
            // 忽略 UART 数据，防止过早到达的字节把状态机拉回 ST_SYNC、取消待执行的暂停。
            if(rx_valid_i && session_active_r && state_r!=ST_COMMIT &&
               state_r!=ST_COMMIT_PREP &&
               state_r!=ST_HALT_WAIT && state_r!=ST_ENTER_WAIT &&
               state_r!=ST_RESP) begin
                if(rx_error_i && state_r!=ST_SYNC) frame_error_r<=1;
                case(state_r)
                    ST_SYNC:begin
                        // 滑动匹配 55 AA 5A A5；连续出现 55 时保留首字节匹配
                        if(rx_error_i)sync_index_r<=0;
                        else case(sync_index_r)
                            0:sync_index_r<=(rx_data_i==8'h55)?1:0;
                            1:sync_index_r<=(rx_data_i==8'haa)?2:((rx_data_i==8'h55)?1:0);
                            2:sync_index_r<=(rx_data_i==8'h5a)?3:0;
                            3:begin
                                if(rx_data_i==8'ha5)begin state_r<=ST_CMD;crc_r<=32'hffff_ffff;frame_error_r<=0;end
                                sync_index_r<=0;
                            end
                            default:sync_index_r<=0;
                        endcase
                    end
                    ST_CMD:begin
                        // CRC 从命令字节开始计算，同步头不参与 CRC
                        cmd_r<=rx_data_i;crc_r<=crc32_byte(32'hffff_ffff,rx_data_i);
                        address_r<=0;length_r<=0;length_zero_r<=1;field_index_r<=0;
                        frame_error_r<=rx_error_i;write_range_valid_r<=0;state_r<=ST_ADDR;
                    end
                    ST_ADDR:begin
                        // 地址按小端序接收
                        case(field_index_r)
                            0:address_r[7:0]<=rx_data_i;1:address_r[15:8]<=rx_data_i;
                            2:address_r[23:16]<=rx_data_i;3:address_r[31:24]<=rx_data_i;
                        endcase
                        crc_r<=crc32_byte(crc_r,rx_data_i);
                        if(field_index_r==3)begin field_index_r<=0;state_r<=ST_LEN;end
                        else field_index_r<=field_index_r+1'b1;
                    end
                    ST_LEN:begin
                        // 长度按小端序接收；长度为 0 时直接进入 CRC 字段
                        case(field_index_r)
                            0:begin length_r[7:0]<=rx_data_i;length_zero_r<=({length_r[31:8],rx_data_i}==32'b0);end 1:begin length_r[15:8]<=rx_data_i;length_zero_r<=({length_r[31:16],rx_data_i,length_r[7:0]}==32'b0);end 
                            2:begin length_r[23:16]<=rx_data_i;length_zero_r<=({length_r[31:24],rx_data_i,length_r[15:0]}==32'b0);end 3:begin length_r[31:24]<=rx_data_i;length_zero_r<=({rx_data_i,length_r[23:0]}==32'b0);end 
                        endcase
                        crc_r<=crc32_byte(crc_r,rx_data_i);
                        if(field_index_r==3)begin
                            field_index_r<=0;payload_index_r<=0;received_crc_r<=0;
                            write_range_valid_r<=(address_r<LOCAL_LIMIT_ADDR)&&
                                                (received_length_w<=MAX_PAYLOAD_BYTES)&&
                                                ((address_r+received_length_w)<=LOCAL_LIMIT_ADDR);
                            payload_last_index_r<=received_length_w[PAYLOAD_ADDR_W-1:0]-1'b1;
                            if(received_length_w>MAX_PAYLOAD_BYTES)frame_error_r<=1;
                            if(received_length_w==0)state_r<=ST_CRC;else state_r<=ST_PAYLOAD;
                        end else field_index_r<=field_index_r+1'b1;
                    end
                    ST_PAYLOAD:begin
                        // 只有 WRITE 允许携带数据；越界或其他命令带数据均判为坏帧
                        crc_r<=crc32_byte(crc_r,rx_data_i);
                        if(cmd_r==CMD_WRITE && payload_index_r<MAX_PAYLOAD_BYTES)
                            staging_mem[payload_index_r[PAYLOAD_ADDR_W-1:0]]<=rx_data_i;
                        if(cmd_r!=CMD_WRITE)frame_error_r<=1;
                        if(payload_index_r==payload_last_index_r)begin field_index_r<=0;received_crc_r<=0;state_r<=ST_CRC;end
                        payload_index_r<=payload_index_r+1'b1;
                    end
                    ST_CRC:begin
                        // 接收主机发送的最终 CRC（小端序），第 4 字节到达时统一校验并执行命令
                        case(field_index_r)
                            0:received_crc_r[7:0]<=rx_data_i;
                            1:received_crc_r[15:8]<=rx_data_i;
                            2:received_crc_r[23:16]<=rx_data_i;
                            3:begin
                                received_crc_r[31:24]<=rx_data_i;
                                // 合法条件：UART/CRC 正确、命令字段约束正确，且 WRITE 时 CPU
                                // 已停止、地址和长度均落在 128 KiB 本地 BRAM 范围内。
                                if(!frame_error_r&&!rx_error_i&&({rx_data_i,received_crc_r[23:0]}==~crc_r)&&
                                   ((cmd_r==CMD_WRITE)||((address_r==0)&&length_zero_r))&&
                                   ((cmd_r==CMD_WRITE)||(cmd_r==CMD_RUN)||(cmd_r==CMD_HALT)||(cmd_r==CMD_PING))&&
                                   ((cmd_r!=CMD_WRITE)||(!cpu_run_o&&write_range_valid_r)))begin
                                    if(cmd_r==CMD_WRITE)begin
                                        if(length_zero_r)begin tx_data_o<=RESP_ACK;last_status_o<=RESP_ACK;tx_valid_o<=1;state_r<=ST_RESP;end
                                        else state_r<=ST_COMMIT_PREP;
                                    end else if(cmd_r==CMD_HALT)begin
                                        quiesce_request_o<=1;state_r<=ST_HALT_WAIT;
                                    end
                                    else begin
                                        tx_data_o<=RESP_ACK;last_status_o<=RESP_ACK;tx_valid_o<=1;state_r<=ST_RESP;
                                        if(cmd_r==CMD_RUN)run_after_response_r<=1;
                                    end
                                end else begin
                                    tx_data_o<=RESP_NAK;last_status_o<=RESP_NAK;tx_valid_o<=1;state_r<=ST_RESP;
                                end
                            end
                        endcase
                        if(field_index_r!=3)field_index_r<=field_index_r+1'b1;
                    end
                    default:begin state_r<=ST_SYNC;sync_index_r<=0;end
                endcase
            end
        end
    end
endmodule
