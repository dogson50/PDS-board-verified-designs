// Application CPU boundary: RV32IM core, I/D caches and two AXI4 masters.
// Memory, address routing, reset generation and IRQ aggregation are external.
// 中文维护说明：本模块是 SoC 中 CPU 子系统的统一接线边界，不包含总线矩阵。
// 内部层级：u_cpu(riscv_top) -> u_core(riscv_core)、u_icache、u_dcache。
// 指令和数据均经过各自的 Cache/AXI 通路；没有本地 TCM，也没有程序初始化 RAM。
// AXI I/D 主口分别接外部互连，Boot SRAM、DDR、MMIO 的译码与仲裁由互连负责。
// 数据 Cache 默认覆盖本地 0x00000000..0x0000ffff，其余 DMA CSR/MMIO 访问走非缓存支路。
// 该配置支持从外部存储执行程序；I-Cache 不使用上述数据缓存范围参数。
// 所有接口属于 clk_i 时钟域，CDC、复位生成、中断汇聚均由外部系统实现。
module cpu_subsystem
#(
    // 通过 core 的 cpu_id_i 进入 mhartid；不是 AXI master 的全局路由 ID。
    parameter CORE_ID = 0,
    // 普通数据访问的可缓存闭区间；板级 CPU-DDR 配置将其设为 CPU 私有
    // DDR 区域，视频 DMA/NPU 共享区由软件使用非缓存地址访问。
    parameter MEM_CACHE_ADDR_MIN = 32'h82000000,
    parameter MEM_CACHE_ADDR_MAX = 32'h8fffffff,
    // 可选条件分支预测与 taken 重定向优化；两项参数均透传给原 CPU。
    // 重定向功能同时要求 ENABLE_BRANCH_PREDICTOR 和其 REDIRECT 开关开启。
    parameter ENABLE_BRANCH_PREDICTOR = 0,
    parameter ENABLE_BRANCH_PREDICTOR_REDIRECT = 0,
    // Use the registered execute branch result for high-frequency builds.
    // This adds a recovery cycle on branches but cuts the decode/issue/ALU
    // combinational path into the fetch PC.
    parameter REGISTERED_BRANCH_REDIRECT = 0,
    parameter REGISTER_DIV_COMPLETE = 0,
    parameter SUPPORT_REGFILE_DISTRIBUTED = 0,
    // The application build uses the registered decode stage to shorten the
    // I-cache-to-issue path.  It adds one front-end cycle, not an ISA change.
    parameter EXTRA_DECODE_STAGE = 1,
    parameter SUPPORT_LOAD_BYPASS = 0,
    // 提前旁路乘法结果的可选实现，启用后需重新检查时序和功能。
    // Keep MUL dependencies on the registered E2/writeback result in the
    // application configuration; this is a timing optimization, not an ISA
    // change.  The scoreboard inserts the required wait cycle.
    parameter SUPPORT_MUL_BYPASS = 0,
    parameter SUPPORT_MUL_E1_BYPASS = 0,
    parameter REGISTER_MEM_COMPLETE = 1,
    // 可选自定义四路 int8 点积指令；它是 CPU 指令扩展，不能代替外部 NPU。
    parameter ENABLE_CUSTOM_DOT4 = 0,
    // 将 33x33 乘法拆成四个并行部分积，减少单个 APM 级联深度。
    parameter USE_PARTIAL_MULTIPLIER = 1,
    parameter MUL_REDUCE_AT_WB = 0
)
(
    // 控制入口：CPU、Cache 和两个 AXI 口共用时钟。
    input             clk_i,
    // 内部高有效异步复位；外部必须保证解除复位同步，协调旧的未完成 AXI 事务。
    input             rst_i,
    // 启动字节地址，4 字节对齐；解除复位后的第一个上升沿由核心采样。
    input      [31:0] reset_vector_i,
    // 已同步的 machine external / timer 电平中断，保持至软件清除中断源。
    input             intr_i,
    input             timer_intr_i,
    output            l2_invalidate_o,
    input             l2_maint_done_i,
    input             l2_maint_error_i,
    output            l2_maint_req_o,
    output     [1:0]  l2_maint_cmd_o,
    output     [31:0] l2_maint_addr_o,

    // Instruction AXI4 master (write channels remain inactive).
    // I 口 AW：为便于统一接矩阵保留写地址通道；底层 I-Cache 不写，AWVALID 恒 0。
    // ADDR 为字节地址，ID 为本地主口事务标识，LEN 编码为拍数减 1。
    // SIZE/BURST 表示每拍字节数/地址递增方式，其他字段是固定的总线属性。
    output            axi_i_awvalid_o,
    input             axi_i_awready_i,
    output     [31:0] axi_i_awaddr_o,
    output      [3:0] axi_i_awid_o,
    output      [7:0] axi_i_awlen_o,
    output      [2:0] axi_i_awsize_o,
    output      [1:0] axi_i_awburst_o,
    output            axi_i_awlock_o,
    output      [3:0] axi_i_awcache_o,
    output      [2:0] axi_i_awprot_o,
    output      [3:0] axi_i_awqos_o,
    output      [3:0] axi_i_awregion_o,
    // I 口 W：不产生写数据，WVALID 恒 0；WSTRB 每一位对应一个字节通道。
    // WLAST 表示突发最后一拍，AXI4 W 通道不携带 WID。
    output            axi_i_wvalid_o,
    input             axi_i_wready_i,
    output     [31:0] axi_i_wdata_o,
    output      [3:0] axi_i_wstrb_o,
    output            axi_i_wlast_o,
    // I 口 B：不产生写事务，BREADY 恒 0；未使用的从机输入可在系统连接时绑常量。
    input             axi_i_bvalid_i,
    output            axi_i_bready_o,
    input       [1:0] axi_i_bresp_i,
    input       [3:0] axi_i_bid_i,
    // I 口 AR：Cache miss 发起 32 字节对齐、8 拍 INCR 的回填读请求。
    // ARVALID && ARREADY 的上升沿表示接受地址；READY 为 0 时请求必须保持稳定。
    output            axi_i_arvalid_o,
    input             axi_i_arready_i,
    output     [31:0] axi_i_araddr_o,
    output      [3:0] axi_i_arid_o,
    output      [7:0] axi_i_arlen_o,
    output      [2:0] axi_i_arsize_o,
    output      [1:0] axi_i_arburst_o,
    output            axi_i_arlock_o,
    output      [3:0] axi_i_arcache_o,
    output      [2:0] axi_i_arprot_o,
    output      [3:0] axi_i_arqos_o,
    output      [3:0] axi_i_arregion_o,
    // I 口 R：每次 RVALID && RREADY 接收一条 32 位指令数据，RLAST 标记回填尾拍。
    // RRESP 非 OKAY 时底层记录取指错误，由 CPU 异常路径处理。
    input             axi_i_rvalid_i,
    output            axi_i_rready_o,
    input      [31:0] axi_i_rdata_i,
    input       [1:0] axi_i_rresp_i,
    input       [3:0] axi_i_rid_i,
    input             axi_i_rlast_i,

    // Data AXI4 master: cached DDR and uncached memory/MMIO accesses.
    // D 口 AW：缓存脏行写回为 8 拍，未缓存 store 为单拍；地址均对齐到 4 字节。
    // AW/W 独立握手；本主口不等待 WREADY 才拉高 AWVALID，允许任一通道先被接收。
    output            axi_d_awvalid_o,
    input             axi_d_awready_i,
    output     [31:0] axi_d_awaddr_o,
    output      [3:0] axi_d_awid_o,
    output      [7:0] axi_d_awlen_o,
    output      [2:0] axi_d_awsize_o,
    output      [1:0] axi_d_awburst_o,
    output            axi_d_awlock_o,
    output      [3:0] axi_d_awcache_o,
    output      [2:0] axi_d_awprot_o,
    output      [3:0] axi_d_awqos_o,
    output      [3:0] axi_d_awregion_o,
    // D 口 W：脏行写回 WSTRB=1111；非缓存 sb/sh 仅启用对应的 1/2 个字节。
    // 缓存 sb/sh 先更新 Cache RAM，之后整行写回到 AXI 时仍使用全部字节使能。
    // 每拍只在 WVALID && WREADY 时前进，停顿期间 DATA/STRB/LAST 保持不变。
    output            axi_d_wvalid_o,
    input             axi_d_wready_i,
    output     [31:0] axi_d_wdata_o,
    output      [3:0] axi_d_wstrb_o,
    output            axi_d_wlast_o,
    // D 口 B：一条写突发只返回一个响应，写数据最后一拍不等于写事务完成。
    // 外部互连必须按主口来源和 ID 将 BID/BRESP 返回本端口。
    input             axi_d_bvalid_i,
    output            axi_d_bready_o,
    input       [1:0] axi_d_bresp_i,
    input       [3:0] axi_d_bid_i,
    // D 口 AR：缓存 miss 读整行，非缓存 load 只读一个对齐 word。
    // lb/lh 的 lane 选择及符号扩展由 LSU 完成，不把窄访问变成窄 AXI beat。
    output            axi_d_arvalid_o,
    input             axi_d_arready_i,
    output     [31:0] axi_d_araddr_o,
    output      [3:0] axi_d_arid_o,
    output      [7:0] axi_d_arlen_o,
    output      [2:0] axi_d_arsize_o,
    output      [1:0] axi_d_arburst_o,
    output            axi_d_arlock_o,
    output      [3:0] axi_d_arcache_o,
    output      [2:0] axi_d_arprot_o,
    output      [3:0] axi_d_arqos_o,
    output      [3:0] axi_d_arregion_o,
    // D 口 R：底层按请求顺序匹配数据/错误；同一 ID 的响应必须维持 AXI 顺序。
    // I/D 默认本地 ID 都为 0，不能仅靠 ID 区分两个主口，互连需另保留来源信息。
    input             axi_d_rvalid_i,
    output            axi_d_rready_o,
    input      [31:0] axi_d_rdata_i,
    input       [1:0] axi_d_rresp_i,
    input       [3:0] axi_d_rid_i,
    input             axi_d_rlast_i
);

// Upstream aligns all AXI addresses to words; subword stores use WSTRB.
// Conservative bus attributes do not disable the internal I/D caches.
// SIZE=2 表示 2^2=4 字节。LOCK=0 不进行独占访问，QOS/REGION=0 不携带附加策略。
// CACHE=0000 是外部 AXI 的保守属性，不决定核心 mem_d_cacheable_o 的内部缓存选择。
// PROT[2:0] 为 指令访问/非安全访问/特权访问；I=101、D=001，符合固定机器级配置。
// 本模块只补齐原 riscv_top 没有导出的标准侧带，不添加 USER、全局 ID 或宽度转换。
assign axi_i_awsize_o   = 3'b010;
assign axi_i_awlock_o   = 1'b0;
assign axi_i_awcache_o  = 4'b0000;
assign axi_i_awprot_o   = 3'b101;
assign axi_i_awqos_o    = 4'b0000;
assign axi_i_awregion_o = 4'b0000;
assign axi_i_arsize_o   = 3'b010;
assign axi_i_arlock_o   = 1'b0;
assign axi_i_arcache_o  = 4'b0000;
assign axi_i_arprot_o   = 3'b101;
assign axi_i_arqos_o    = 4'b0000;
assign axi_i_arregion_o = 4'b0000;
assign axi_d_awsize_o   = 3'b010;
assign axi_d_awlock_o   = 1'b0;
assign axi_d_awcache_o  = 4'b0000;
assign axi_d_awprot_o   = 3'b001;
assign axi_d_awqos_o    = 4'b0000;
assign axi_d_awregion_o = 4'b0000;
assign axi_d_arsize_o   = 3'b010;
assign axi_d_arlock_o   = 1'b0;
assign axi_d_arcache_o  = 4'b0000;
assign axi_d_arprot_o   = 3'b001;
assign axi_d_arqos_o    = 4'b0000;
assign axi_d_arregion_o = 4'b0000;

// 唯一子实例同时包含核心和两个 Cache；参数透传，信号不经过额外流水寄存器。
// clk/rst/IRQ/reset_vector 直接进入原实现，因此本层既不延迟 IRQ，也不提供启动握手。
// 接 DDR 时由外部系统先准备程序/等待初始化，再释放 CPU；本模块不承担 Boot loader。
riscv_top
#(
    .CORE_ID(CORE_ID),
    .MEM_CACHE_ADDR_MIN(MEM_CACHE_ADDR_MIN),
    .MEM_CACHE_ADDR_MAX(MEM_CACHE_ADDR_MAX),
    .ENABLE_BRANCH_PREDICTOR(ENABLE_BRANCH_PREDICTOR),
    .ENABLE_BRANCH_PREDICTOR_REDIRECT(ENABLE_BRANCH_PREDICTOR_REDIRECT),
    .REGISTERED_BRANCH_REDIRECT(REGISTERED_BRANCH_REDIRECT),
    .REGISTER_DIV_COMPLETE(REGISTER_DIV_COMPLETE),
    .SUPPORT_REGFILE_DISTRIBUTED(SUPPORT_REGFILE_DISTRIBUTED),
    .EXTRA_DECODE_STAGE(EXTRA_DECODE_STAGE),
    .SUPPORT_LOAD_BYPASS(SUPPORT_LOAD_BYPASS),
    .SUPPORT_MUL_BYPASS(SUPPORT_MUL_BYPASS),
    .SUPPORT_MUL_E1_BYPASS(SUPPORT_MUL_E1_BYPASS),
    .REGISTER_MEM_COMPLETE(REGISTER_MEM_COMPLETE),
    .MEM_WB_ALIGN(1),
    .DPORT_REQUEST_SKID(1),
    .ENABLE_CUSTOM_DOT4(ENABLE_CUSTOM_DOT4),
    .USE_PARTIAL_MULTIPLIER(USE_PARTIAL_MULTIPLIER),
    .MUL_REDUCE_AT_WB(MUL_REDUCE_AT_WB)
)
u_cpu
(
    .clk_i(clk_i),
    .rst_i(rst_i),
    .reset_vector_i(reset_vector_i),
    .intr_i(intr_i),
    .timer_intr_i(timer_intr_i),
    .l2_invalidate_o(l2_invalidate_o),
    .l2_maint_done_i(l2_maint_done_i),
    .l2_maint_error_i(l2_maint_error_i),
    .l2_maint_req_o(l2_maint_req_o),
    .l2_maint_cmd_o(l2_maint_cmd_o),
    .l2_maint_addr_o(l2_maint_addr_o),
    .axi_i_awvalid_o(axi_i_awvalid_o),
    .axi_i_awready_i(axi_i_awready_i),
    .axi_i_awaddr_o(axi_i_awaddr_o),
    .axi_i_awid_o(axi_i_awid_o),
    .axi_i_awlen_o(axi_i_awlen_o),
    .axi_i_awburst_o(axi_i_awburst_o),
    .axi_i_wvalid_o(axi_i_wvalid_o),
    .axi_i_wready_i(axi_i_wready_i),
    .axi_i_wdata_o(axi_i_wdata_o),
    .axi_i_wstrb_o(axi_i_wstrb_o),
    .axi_i_wlast_o(axi_i_wlast_o),
    .axi_i_bvalid_i(axi_i_bvalid_i),
    .axi_i_bready_o(axi_i_bready_o),
    .axi_i_bresp_i(axi_i_bresp_i),
    .axi_i_bid_i(axi_i_bid_i),
    .axi_i_arvalid_o(axi_i_arvalid_o),
    .axi_i_arready_i(axi_i_arready_i),
    .axi_i_araddr_o(axi_i_araddr_o),
    .axi_i_arid_o(axi_i_arid_o),
    .axi_i_arlen_o(axi_i_arlen_o),
    .axi_i_arburst_o(axi_i_arburst_o),
    .axi_i_rvalid_i(axi_i_rvalid_i),
    .axi_i_rready_o(axi_i_rready_o),
    .axi_i_rdata_i(axi_i_rdata_i),
    .axi_i_rresp_i(axi_i_rresp_i),
    .axi_i_rid_i(axi_i_rid_i),
    .axi_i_rlast_i(axi_i_rlast_i),
    .axi_d_awvalid_o(axi_d_awvalid_o),
    .axi_d_awready_i(axi_d_awready_i),
    .axi_d_awaddr_o(axi_d_awaddr_o),
    .axi_d_awid_o(axi_d_awid_o),
    .axi_d_awlen_o(axi_d_awlen_o),
    .axi_d_awburst_o(axi_d_awburst_o),
    .axi_d_wvalid_o(axi_d_wvalid_o),
    .axi_d_wready_i(axi_d_wready_i),
    .axi_d_wdata_o(axi_d_wdata_o),
    .axi_d_wstrb_o(axi_d_wstrb_o),
    .axi_d_wlast_o(axi_d_wlast_o),
    .axi_d_bvalid_i(axi_d_bvalid_i),
    .axi_d_bready_o(axi_d_bready_o),
    .axi_d_bresp_i(axi_d_bresp_i),
    .axi_d_bid_i(axi_d_bid_i),
    .axi_d_arvalid_o(axi_d_arvalid_o),
    .axi_d_arready_i(axi_d_arready_i),
    .axi_d_araddr_o(axi_d_araddr_o),
    .axi_d_arid_o(axi_d_arid_o),
    .axi_d_arlen_o(axi_d_arlen_o),
    .axi_d_arburst_o(axi_d_arburst_o),
    .axi_d_rvalid_i(axi_d_rvalid_i),
    .axi_d_rready_o(axi_d_rready_o),
    .axi_d_rdata_i(axi_d_rdata_i),
    .axi_d_rresp_i(axi_d_rresp_i),
    .axi_d_rid_i(axi_d_rid_i),
    .axi_d_rlast_i(axi_d_rlast_i)
);

endmodule
