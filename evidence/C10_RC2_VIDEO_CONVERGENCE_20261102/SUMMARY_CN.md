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

## 真实物理结果与诊断交付

诊断版实际综合57971 LUT、51416 FF、241.5 DRM、156 APM、5517 LUTRAM，相比冻结版+2368 LUT/+3081 FF/+16 LUTRAM。Seed5/decon1最坏拥塞258.06%→226.22%，>200窗口9→5、>100窗口44→43、线长738328→736827。100010/100010 Route及Hold优化完成，但Slow CPU -0.839ns、NPU -0.549ns、RX -0.032ns、DDR -0.005ns均为真实Setup失败，禁止生成板测位流。另有真实首级CDC与诊断复位同步器边界待补齐。HDMI27×4仍通过，原始失败STA及SHA完整保留。

修复工程`rc2_video_diag_r1/timing_repair_r1`只修约束与物理实现，不改RTL。151条Map约束零错误。工具拒绝通用手册的performance模式；实际采用normal，请求权重80而Router内部打印90，保留原日志，不声称内部值就是80。无Seed搜索。最后布局最坏306.87%、>100窗口35、>200窗口9、线长895154，相比冻结258.06%/44/9/738328，拥塞及线长退化；这是诊断镜像，不是PPA优化候选。随后100033/100033网络全布通、未布线/过用0、Hold优化完成。

隔离脚本曾误将输出表路径绝对化，PDS强制Map清理了本次新诊断工程的后级输出。10份报告/Route已按原SHA恢复；原Map、PLC、Hold ADF三个中间文件无法字节恢复。独立pre-hold Route ADF `b94180b7...`及全部原STA数据库仍在，冻结RC2/RC1/V1/CPU175不变。逐文件记录见`timing_repair_r1/OUTPUT_PATH_INCIDENT.json`。PDS拒绝Route ADF作为PLC入口，因此明确执行了一次新Seed5/decon1布局，不将其冒称原布局或丢失原件。

修复版Slow/Fast Setup、Hold、Recovery、Removal全部零失败；Slow Setup CPU/NPU/RX/DDR为0.354/0.293/0.183/0.023ns，Fast DDR Hold最低0.009ns。HDMI27×4最低余量5.548/3.119/5.145/4.592ns。四域mailbox、held→真实MMIO RAM、全部存活FIFO/Gray及18个reset同步器clear脚范围逐项核查；普通路径未豁免。2/3/4号读客户端命令恒0，物理payload已被消除，只约束仍存活的指针。153脚、Bank、PG2L200H-6FBB676及Boot INIT身份匹配；13条Map诊断与冻结RC2一致。独立DRC/完整外部I/O正式签核仍未证明。

独立SRAM位流SHA `39f00f93593ebde974316a585573b2cc1737592247355489450527edae13f32b`；优化ADF `a0c2cfa7d825923a2c41b961efec9cc688ce1797338ed704a4bcd2a27935eeba`。3444B只读固件、运行脚本、原RC2回滚文件在外部`timing_repair_r1/board_package/`，SHA/语法/未授权停止预检通过。发送前有界等待PHY/HDMI及静态ARP就绪，首帧ID0必须有真实sequence_seen；一次1317包/921600像素、1440块、115200native、7200AW/B、1clean commit、零错误，再做一次停流后的冷DDR逐像素/CRC `1a0dabc3`检查。R0计数不是逐帧像素时序证明，数据检查合格后仍须真实显示器验收。

当前没有新板卡操作；冻结位流fae3063e...保持。唯一下一动作是获得本诊断镜像的一次易失配置授权，持原真实排他锁执行有界完整帧诊断，查出实板第一故障节点。未授权前不配置、不发包、不打开串口；不写Flash/SD。完整720p视频门禁尚未通过。
