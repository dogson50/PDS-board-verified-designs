# ADR-04：视频 DDR 直读与原子检测显示

状态：RC2独立综合/INIT/Place/Route及显式内部Slow/Fast报告通过；同次CPU/R0/HDMI联合尚在验证。RC1冻结，不继承物理资格。

问题：生产 W0 存储小端 B/G/R/0 的 32bit 像素，旧 NPU reader 读取固定地址的紧密 RGB888。CPU 的视频 L1 缓存不能靠 fence 失效；整帧 CPU 搬运不应成为正式数据流。

选择：复用 W0、共享 native DMA 和原预处理，仅新增格式 reader、四阶段帧租约及 8 框 OSD。W0 最终 B 完成且整帧无 BRESP 错误后发布完成序号。暂停新帧接纳，等当前帧完成或真实 abort ACK、parser quiet 后，将 bank/base/frame_id 稳定提交 NPU。NPU 每帧读取 360 条偶数行、1,843,200B，转换为 RGB pair；原 letterbox/量化/TILE4 及全部 Graph74 保留。预处理输出 Fence 后释放源帧；权重常驻，原生产 rearm 保持。

地址：仅 camera 客户端可直接访问 DDR local 三个视频 bank，base 为 0、0x01000000、0x02000000，每帧 3,686,400B。其他客户端仍保留原 0x10000000 转换。不新增 CPU cache alias，不让 CPU 读取视频像素。

显示：CPU 从正式 post 窗口读全部检测记录，提交 OSD staging；帧边界原子更新，最多显示前 8 框，NPU 的 64 条输出能力不变。坐标 x×2、y=(y−140)×2 后裁剪。保留 source frame_id，允许复用最近完整结果，显示年龄按刷新递增；不声称框对应当前正在显示的同一采集帧。空检测清旧框。RGB/DE/HS/VS 同增一拍。

失败策略：非法 bank、长度/keep/last、读错/超时、覆盖 leased bank、缺坐标、忙时改 staging 均拒绝。NPU 单域异常 reset fail-closed，租约保持暂停，要求协调全局恢复；不在仍有 DDR 事务时强制释放。W0 任一 burst 的 BRESP 错误累积到整帧，不提交坏帧给 NPU/R0。

证据：`evidence/C10_VIDEO_DDR_20261031`。两工具完整 W0→DDR→lease→reader→原预处理两帧 PASS；模块 PDS 为 1277 LUT/1309 FF/0 DRM/0 APM/0 LUTRAM。真实 CPU/FreeRTOS→Graph74→实际 post→OSD 三帧联合 PASS，222算子/189卷积、检测4/4/0、250,921,625CPU周期，1661.360秒。RGB888 diagnostic 帧保留原 Full74 Golden；实际 RGB565/零图仅预处理独立参考与计算输入响应/协议资格。实际hdmi_readout对齐另经两工具1843200像素通过；不拼接为真实R0 DDR显示链路PASS。静态权重仍SIM_ONLY，不含同次SD、BOARD或最终face模型资格。

实施：endpoint ABI 0x50313704，视频状态页 0x0b0/0x0b4/0x0b8，OSD 页 0x700。仅隔离 RC2 接入顶层。RC2实测55672 LUT/49200 FF/241.5 DRM/156 APM/5501 LUTRAM；实际Boot INIT、153管脚及映射稳定bundle的全部34个源位核对通过。唯一Place最坏279.47%、超100/200窗口50/8、线长823868；窗口和线长比RC1恶化，不宣称物理优化。唯一Route288.782秒、97569/97569网络全通，Hold优化及显式Slow/Fast报告通过，10组新CDC原8ns合同按物理端点逐一覆盖；不扫Seed。分层R0两工具通过，其中CPU记录为重放。同次CPU/R0/HDMI首帧原图Golden、实际4检测和921600显示像素已通过，整条三帧测试未结束，不计整体PASS。独立连续推理固件去除首帧参考图要求及三帧退出，权重只装一次；SD-required与SIM_ONLY分别构建，尚未执行这些新二进制。外部IO、独立DRC、同次完整SD推理和BOARD仍独立阻塞。RC1源码/固件/ADF保持不变。
