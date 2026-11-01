# USB板卡审计与RC2首测决策

**KEEP HDMI修复候选；非破坏性准备已收尾，未生成新bitstream、未操作板卡。** 源码基线`c665d5a`，正式RTL/约束不变；RC1、原RC2、V1及CPU175保留。

| 问题 | 结论 |
| --- | --- |
| V1.2资料 | 手册、CORE/BASE定位图、原例程支持PG2L200H/FBB676设计。客户版SCH仅三页连接器电路，不是完整BOM/CORE DDR原理图；现场修订未观察。 |
| E/F差异 | 手册RTL8211F-CG；PCB尾部两处RTL8211E-VB未关联到已放置实例。E/F PHY ID为001cc915/001cc916，延时寄存器不同，不能当同器件。 |
| PCB走线 | 无可靠原生实例/线段解码，未取得TXC/TXD长度差；不报mm/ps。BASE不能替代CORE/连接器全链路及介电资料。 |
| 引脚/DDR | 153实际绑定与候选FDC一致；USB例程独立对照128端口。DDR参考时钟两处SSTL/HSTL差异已追溯到冻结已验收V1，未改约束。IP几何/1000MT/s一致，现场顶标待确认。 |
| HDMI | 自身Route96337/96337，0未布线/过用；27端点四组全覆盖，Slow Setup/Hold +5.549/+3.117ns，Fast +5.146/+4.591ns，TNS=0。PCB预算未正式签核。 |
| 远端 | SSH成功；COM7 CP210x、FTDI A/B Present/OK。队友measure/PDS综合与锁仍在；JTAG、供电、921600实际通信和占用许可未确认。 |

## 新消除的验证缺口

**原Boot INIT→真实UART下载→CPU DDR CRC组件PASS**，31.718秒、2217091 CPU周期；839B，ACK/NAK7/1，坏CRC被拒绝，AW/AR/B2048/2048/2048，两遍4KiB模式、CRC`48715463`、61字节UART、独立物理数据/guard/B排空均通过。r1缺Boot私有DDR窗口、r2 BREAK后3bit空闲不足的失败原件保留；r3两个不混叠窗口及合法20bit空闲通过。生产工具用20ms BREAK/5ms等待，DUT/Boot/固件/断言未放宽。

资源保持**55603 LUT、48335 FF、241.5 DRM、156 APM、5501 LUTRAM**。无新综合、Place、Route、Graph74或长SD重跑。

## 首测门禁与最短路径

1. 现场一组信息：CORE/BASE丝印修订、PHY/DDR顶标、J20/J24帽位及附件。RC2的17个L6/L7脚为3.3V，USB摄像头说明要求2.5V，必须先确认兼容，不直接改跳线。
2. 用户和占用者共同确认维护窗口，按原流程释放锁；之后才检查真实JTAG/供电/UART或配置冻结旧镜像。USB枚举不能证明FPGA供电或JTAG。
3. 新RC2配置前还需最终合法性/DRC处置、同源易失位流及SHA。Map122条约束无诊断和Route合法性不等于独立DRC；DeviceMap2011/2018/2009保留。官方文档/已有命令库存未确认独立checker，不伪造PASS。官方说明L4/L5同时使用时SCBV无效，不复制任意旧值。

**下一步**：现场身份/电压与维护许可 → 冻结V1健康/回滚核实 → 新RC2合法性及位流 → 本次839B UART/DDR诊断 → HDMI → SD/NPU/Camera分级。首次不测Ethernet、网线断开，映射6个TX常0；RGMII保持PENDING。最终face checkpoint不阻塞CPU/UART/DDR首测，COCO不是face证据。

矩阵`BOARD_IO_CONTRACTS.json`，来源/SHA/冻结Git索引`SOURCE_INDEX.json`，决策/失败索引`RESULT.json`，Boot闭环`UART_BOOT_SMOKE_R3.json`。原USB只读；外部原始/衍生数据在`vision_video_r1/usb_board_audit_20261101`，小包在`first_board_packet_20261101`。命令见`FIRST_TEST_CN.md`。清理0文件/0B，无Push/Merge/Tag。
