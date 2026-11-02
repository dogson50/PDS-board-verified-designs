# RC2完整视频连续收敛

最终门禁仍未通过：真实Ethernet 1280×720→DDR→干净W0 commit→R0全帧→HDMI彩条。冻结RC2绿色OSD/基础实板资格保留，不等于完整视频通过。

## 已完成的边界验证

- 从45498ee继续，1280×4扩为1280×10。真实CAM0头/FCS、1400B载荷（19包，末包400B）、125MHz接收、20μs包周期；保持32bit FIFO、640像素FDMA块、256bit native及AXI协议。
- 两帧逐像素DDR/R0核对，每帧12800像素、20块、1600 native beats、100 AW/100 B；跨5760边界地址连续。`raw/r10_boundary_transactions.csv`保留第8～11块及完整AW/B、FIFO/输入状态，AW45地址0x5a00，实际覆盖实板首错。
- 丢包、坏FCS、FIFO溢出、真实abort ACK恢复、BRESP错误阻止clean commit/R0、四域CDC/MMIO背压/缺时钟超时均通过。r9故障注入期望常数算错导致FAIL，原件保留；r10用独立注入AW事件核对每个错误B响应，12/12一致。
- 固定`tready=1`不支持反压。写FIFO满且输入有效时上报overflow，admission关闭帧并abort；当前事务排空、双指针复位/guard、真实ACK后才释放slot。测试证实溢出帧不commit，下一帧完整恢复；不据此认定实板DMA或PHY根因。
- 真实PHY引脚、实板竞争与720p完整长度尚未覆盖；60条既有ModelSim警告保持可见，归类见原诊断证据，不作为隐藏失败。

## 当前实施

隔离`rc2_video_diag_r1`只增加被动四域快照及四个glue文件，不改视频/HDMI协议。CPU125/NPU50、Boot、Cache、NPU、全部外设保留。只一次Seed5/decon1；综合24分钟、Place15、Route30、Hold15，资源门禁LUT64000/FF54000/DRM260/APM156，工具错误/持续10分钟无进展停止。物理/位流资格必须来自本候选，不能继承冻结RC2报告。

新位流合格后才申请易失配置授权，持真实排他锁执行一次有界720p测试，前后快照及DDR读回区分RX/FCS→admission→FIFO/abort→AW/B→commit→R0首个故障；计数链完整仍须HDMI实际画面验收。不写Flash/SD、不重跑基础健康或NPU、不Seed Sweep、不Push/Merge/Tag。
