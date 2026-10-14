# r12 完整 P&R 与时序结论

2026-10-14，PDS 2025.2 build211867，PG2L200H-6FBB676，布局seed=2，NPU=0，CPU目标保持200 MHz。compile、synthesis、map、placement、routing、route optimize、全域timing和bitstream均完成。**已报告的内部/受约束时序检查PASS；CPU侧实板检查另已通过，外部IO预算及完整视频验收PENDING。**

当前候选为 `evidence/build/c09_b044_integrated_candidate.sbit`，9,188,552字节，SHA256：

```text
4b19f871c35c16441bc5ffaded6afb4028de71f528dd52b189aa1bf240bf8b58
```

归档时404项RTL/IP/约束/构建Tcl与r12输入清单完全一致。完整原始报告见 [r12目录](../evidence/build/r12/)，机器可读结论见 [r12_acceptance.json](../evidence/build/r12_acceptance.json)，构建输出见 [PDS日志](../evidence/build/pds_console_20261014_r12.log)。r3/r6/r7/r8/r9及失败尝试保留为历史证据。

## 资源与改进

| 物理资源 | r12使用 / 可用 |
|---|---:|
| LUT（含常量/旁路） | 28,005 / 159,800 |
| FF | 26,723 / 319,600 |
| DRM物理网格 | 162 / 415 |
| APM物理网格 | 3 / 370 |
| IO | 136 / 400 |
| GPLL / PPLL | 4 / 10；2 / 10 |
| USCM / HCKB | 7 / 32；24 / 120 |

实体统计的DRM36K等效量为161，不能与物理网格数混用。r3为319个DRM网格，r9为177，r12为162：相对r3节省157个（49.2%），相对r9再省15个。L2每way改成独立、无条件的同步读端口，提前登记读set；元数据比较与FSM不再驱动数据RAM读地址/使能。请求/响应状态周期保持，独立内存参考模型的12,000次操作及7次全缓存维护通过。

TX payload字节寄存器改成每拍采样，去除半周期CE比较链，包外数据仍不会被发送。预测器在valid保护下直接比较已初始化的tag，保留目标/调试表的复位语义；60,000周期等价检查覆盖14次复位及非分支指令。

Boot的分字节独立地址尝试r10破坏PDS BRAM推断，已中止并恢复完整字写法。当前使用`syn_maxfan=16`（ADS UG990102 §8.2.14）；综合审计仍显示部分Boot地址网扇出65，因此不宣称它已完成驱动复制。时序改善以实际报告为准。

## 全域检查

每类检查跨全部已分析时钟组的最小slack，单位ns：

| 检查 | Slow | Fast |
|---|---:|---:|
| Setup | +0.065 | +0.429 |
| Hold | +0.054 | +0.040 |
| Recovery | +0.099 | +1.950 |
| Removal | +0.161 | +0.120 |
| Minimum pulse width | +0.035 | +0.035 |
| Skew | +0.211 | +0.240 |

| Slow setup时钟组 | WNS/ns | 失败端点 |
|---|---:|---:|
| CPU200 → CPU200 | +0.065 | 0 / 64,252 |
| ref125 → ref125 | +0.500 | 0 / 10,227 |
| DDR → PHY组1 / 组0 | +0.100 / +0.113 | 0 |
| DDR内部 | +0.914 | 0 |
| RGMII外部RX launch → IO capture | +0.177 | 0 |
| RGMII RX内部 | +2.380 | 0 |
| pix74.25内部 | +4.897 | 0 |

相较r9，CPU setup从−1.189变为+0.065，ref125从−0.314变为+0.500，DDR跨域−0.019也关闭。最差CPU路径为Boot提交索引到I副本BRAM写数据输入，见[CPU关键路径](../evidence/build/r12_cpu_paths.txt)。65 ps裕量较小，本轮保留这个已通过布局结果；已通过CPU侧实板长测，长期温度/联合视频稳定性仍待验证。

## 约束审计与边界

W0 FIFO同步释放链异步置位为1，实际综合单元是GTP_DFF_P，其异步引脚为P，布线后映射为RS。r12仅对`rst_w_sync[1:0]/P`、`rst_r_sync[1:0]/P`施加入口例外；其级间D路径及叶节点恢复仍受时序检查。r11曾因正则只接受单bit而未匹配综合前的向量对象，解析失败已保留。

[最终例外审计](../evidence/build/r12_exception_audit.json)显示：两corner各707条max-delay setup路径、6条max-delay recovery路径均为正裕量；Slow最小分别+2.267/+1.329 ns。同域max-delay记录共12条，全部是事件同步首级的RS恢复路径，没有同域数据setup例外。原生AXI桥的同域警告仍保留在日志中，不能只依赖警告文本判断真实命中范围。

`no_clock=0`，组合环/锁存器为0；仍有37个无input-delay端口、122个无output-delay端口及1项virtual-clock诊断。原生DDR PHY、异步管理接口与HDMI/RGMII TX外部接收器预算尚需逐项确认。**本时序报告不能替代全板级IO签核或视频实板验收，整体仍未verified。**
