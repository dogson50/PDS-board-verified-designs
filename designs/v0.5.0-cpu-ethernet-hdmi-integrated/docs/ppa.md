# r9 完整 P&R 与时序结论

2026-10-14，PDS 2025.2 build211867，PG2L200H-6FBB676，布局seed=2，NPU=0，CPU目标200 MHz。compile、synthesis、map、placement、routing、route optimize、全域timing和bitstream均完成；42,923条网络全部布通。**时序验收FAIL，实板验收PENDING。**

最终候选为 `evidence/build/c09_b044_integrated_candidate.sbit`，9,188,552字节，SHA256：

```text
d0d65025ba96f22220d829e21a94868d37ace3f14beecb6729a560a7297cd892
```

归档时当前RTL/IP/约束/构建Tcl与r9输入清单一致。完整原始报告见 [r9目录](../evidence/build/r9/)，机器可读结论见 [r9_acceptance.json](../evidence/build/r9_acceptance.json)，构建输出见 [PDS日志](../evidence/build/pds_console_20261014_r9.log)。旧r3/r6/r7/r8仅保留为历史构建证据。

## 资源

| 物理资源 | 使用 / 可用 |
|---|---:|
| LUT（含常量/旁路） | 28,038 / 159,800 |
| FF | 26,717 / 319,600 |
| DRM物理网格 | 177 / 415 |
| APM物理网格 | 2 / 370 |
| IO | 136 / 400 |
| GPLL / PPLL | 4 / 10；2 / 10 |
| USCM / HCKB | 7 / 32；26 / 120 |

实体统计的DRM36K等效量为175.5，APM为4；不要将其与物理网格数混用。早期r3需要319个DRM网格，缩小R0回传FIFO后为177，节省142个（44.5%）。FIFO4096已完成两帧720p物理ODDR/FCS/像素仿真。

## 全域检查

下表为每类检查跨全部已分析时钟组的最小slack，单位ns。

| 检查 | Slow | Fast |
|---|---:|---:|
| Setup | **−1.189** | +0.429 |
| Hold | +0.047 | +0.041 |
| Recovery | **−2.288** | **−1.209** |
| Removal | +0.146 | +0.134 |
| Minimum pulse width | +0.035 | +0.035 |
| Skew | +0.211 | +0.240 |

Slow setup分域：CPU200为−1.189（3,684个失败端点，TNS−990.365），ref125为−0.314（5个端点），DDR PHY域间为−0.019（1个端点）；DDR内部+0.238、RGMII RX内部+2.474、pix74.25内部+5.472。上述正裕量只描述对应已约束路径，不能替代外部IO或实板验收。

`no_clock=0`，组合环/锁存器为0；仍有37个无input-delay端口、122个无output-delay端口及1项virtual-clock诊断。原生DDR约束、异步管理接口与HDMI/RGMII TX外部预算必须分别审查；全板级IO时序为PENDING。

## 下一轮优先处理

1. Boot SRAM写地址扇出及BRAM布局：最差路径无组合逻辑，扇出65，布线5.663 ns，占数据路径96.4%。当前I/D地址双副本仍不足，需按存储bank分布驱动并检查布局；同时处理L2 BRAM与fetch地址选择的后续关键路径，不能只追单条WNS。
2. 125 MHz回传TX的byte-index到payload寄存器CE路径，适合分段计算/提前登记控制；回归逐包FCS和像素比对。
3. W0 abort复位到本地reset-release链的RS端点仍报recovery违例，现有C引脚例外未消除该最终路径。先核对实际同步释放拓扑及映射引脚，区分复位入口与叶节点，不能扩大到整个域的false-path。
4. DDR PHY域间−0.019 ns及外部HDMI/RGMII TX预算仍待关闭。继承AXI桥约束的同域max-delay警告也需专项审查。

r9的事件同步首级4 ns上界已在最终例外表中匹配，相关跨域数据路径不再失败；[匹配记录](../evidence/build/r9_video_cdc_exception_matches.json)同时保留其对首级RS引脚的影响。CPU目标保持200 MHz，时序结论为FAIL。
