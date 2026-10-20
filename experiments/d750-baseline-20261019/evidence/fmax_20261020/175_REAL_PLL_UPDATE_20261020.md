# D750 v0.4：175 MHz 实际 PLL 候选复核（2026-10-20）

本轮把“175 MHz 目标约束”和“实际 PLL 输出”分开验证。实验目录为
`A:/PDS-D750-lab-20261020/target175-pll-seed8-clean`，候选使用 seed8、175 MHz FDC，
并将 SoC 顶层实例从 `cpu170_pll` 改为 `cpu175_pll`。

## PLL 配置证据

输入参考时钟为 125 MHz。Pango `GTP_GPLL` 行为模型验证了：

```
IDIV=5, MDIV=1, ODIV0=6, FOUT=42, VCO=1050 MHz
125 / 5 * 42 / 6 = 175 MHz
```

ModelSim 输出为 `baseline=170.212765957 MHz`、`candidate=175.000000009 MHz`、占空比
`0.4999995`，结果为 `PLL_MODEL_PASS`。这只证明厂商仿真模型和参数计算一致，不能替代
器件实测。证据文件：`A:/PDS-D750-lab-20261020/pll175-model-acc/RESULT.json`。

## 完整实现结果

候选完成综合、dev_map、place、route、route_optimize 和 report_timing。完整多角 STA：

| 项目 | 结果 |
|---|---:|
| 请求 CPU 时钟 | 175.000 MHz |
| 综合/实现估算 Fmax | 167.8613 MHz |
| soc_clk_170 Setup WNS | −0.243 ns |
| soc_clk_170 Setup TNS | −2.818 ns |
| 失败端点 | 34 |
| 最小 Hold Slack | +0.021 ns |
| Bitstream | 未生成（STA 未通过）|

最差路径已转移到 CPU Decode/ALU 计算：

```
execute_ctrl3_up_Decode_UOP_lane0[11]/opit_0_srl
 -> d2el_addchunk_l0_g2_sum{0,1}_q[7]
logic 1.918 ns, route 3.531 ns, WNS −0.243 ns
```

其次是 late0 `SRC2[4]` 到 `N15948.eq_*` 比较路径（WNS −0.213 ns），以及
`d2el_cache_data_q[12]` 到 `N15985.eq_5`（WNS −0.119 ns）。这些路径均在 CPU 内部，
不是 DDR 外设路径。完整报告 SHA256：
`9b8bf922c45379ffc16aa5941c4aa951dbd5c9c4bbb882c68ef42887ce5e51fd`。

## 对照与结论

原 175 MHz 诊断 seed8 使用 170 MHz PLL，曾得到 WNS −0.026 ns；该结果不能作为真实
175 MHz 证据。换成匹配的 175 MHz PLL 后重新完整实现反而得到 −0.243 ns，说明 PLL
参数变化会改变时钟树和物理实现，必须对匹配候选重新布局布线和 STA。

本轮没有生成 bitstream，也没有进行 FPGA 下载或实板 CoreMark。因而 D750 CPU **尚未
证明稳定运行在 175 MHz**。现有 170 MHz 实板基线仍为 performance 5.351276775、
validation 5.325321794 CoreMark/MHz，不能把本轮仿真或 PLL 模型结果换算成实板性能。

## 相关筛选

`syn_srlstyle=registers` 的 WRITE_MASK 两级候选功能仿真与基线完全一致，但完整 P&R
WNS 为 −0.243 ns、失败端点 34，较原 seed8 −0.026 ns 恶化，已停止该方向。功能回归
证据在 `A:/PDS-D750-lab-20261020/maskff-simulation/simulation/RESULT.json`。
