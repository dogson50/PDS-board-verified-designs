# 175 MHz 候选功能仿真归档

运行目录：`A:\PDS-D750-lab-20261020\real175-functional-sim`。

该回归使用与冻结基线相同的 CPU/L1/L2/AXI 行为 RTL，仅用于确认真实 175 MHz 物理候选没有引入功能变化；它没有物理 DDR PHY，也不等同于 FPGA 实板测试。

| 模式 | 通过 | 周期 | 统计 `[core_cycles, ...]` | L2 hit/miss | CRC | exact_match |
|---|---|---:|---|---|---|---|
| performance | true | 1,943,432 | `[1470008,471,517203,8,106,366,366,0]` | 106/366（22.45763%） | e9f5/e714/1fd7/8e3a/fcaf | true |
| validation | true | 1,953,134 | `[1472456,446,523019,8,82,366,366,0]` | 82/366（18.30357%） | 18f2/e3c1/0747/8d84/c64e | true |

`performance_RESULT.json`、`validation_RESULT.json` 和 `SHA256.json` 保存在本目录，可独立复核。两种模式均与对应 `original_*` 字段逐项一致。

边界：这是 ModelSim CPU/L1/L2/AXI + behavioral DDR 回归；尚未执行共享 FPGA 板卡下载、175 MHz 时钟实测、DDR stress 或实板 CoreMark。
