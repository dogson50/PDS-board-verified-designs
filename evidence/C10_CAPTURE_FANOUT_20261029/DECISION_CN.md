# N34513局部优化：物理对照结束，不进入Route

保留原正确INIT的392.5 DRM基线；优化只在`capture_fanout_r1`隔离副本，未改main、V1、CPU175、上游C10或板卡。

## 实测结果

| 指标 | 正确INIT基线 | 正相capture_enable、syn_maxfan128 |
| --- | ---: | ---: |
| CPU / NPU | 125 / 50 MHz | 125 / 50 MHz |
| DRM | 392.5 | 392.5 |
| LUT / LUTRAM | 102128 / 9521 | 102318 / 9521 |
| FF / APM | 100499 / 569 | 100719 / 569 |
| shadow CE驱动数 / 最大负载 | 1 / 27648 | 217 / 128 |
| 最坏估计拥塞 | 338.68% | 297.40% |
| 超100%窗口 | 66 | 82 |
| 布局估计线长（原始单位） | 2668819 | 2499214 |
| 布局WNS / TNS（原始单位） | -1249 / -21458 | -1240 / -7322 |

模块局部59049组四态控制与快照更新PASS，原运算语义不变，Full74按同源等价计算复用，未重新运行。唯一整机综合828.281秒，所有RAM层级变化为0；Device Map76.078秒、Placement567.906秒。映射仍保留最大128负载的副本。没有Route、物理STA或bitstream资格。

## 因果判断与停止条件

原N34513是快照捕获使能：27728个CE负载中27648个属于四组shadow。不是clock/reset。只读原布局导出的27700个相关打包单元跨9个粗区域，含邻居，不能当作精确逐pin坐标。

单变量优化减少了全阵列控制扇出，拥塞降低12.1885%、估计线长降低6.36%，但未达到预设20%改善门槛，最坏仍超过200%，超限窗口增加。因此本路线封存为**局部映射有效、物理改善不足**，不启动Route，不再扫描布局参数，也不把它当作完整SoC可布线证明。

新最坏窗口site`(522,1140)..(569,1217)`贡献为共享DMA55%、compute26%、chain_writer17%，DRM/APM各100%；另一个窗口compute贡献86%。这证明N34513不是唯一阻塞。层级占比只能指导下一次只读连线/端口归因，不能单独证明布线成因或直接强加floorplan。

## Boot审计与证据

`BOOT_INIT_LANE_AUDIT.json`保留首轮FAIL：检查器未识别3个RAM的复制写地址寄存器。`BOOT_INIT_LANE_AUDIT_R2.json`核对复制GTP_DFF_CE的D、CLK、CE、复位、INIT及GRS参数与原版一致后，48个RAM的实际DIA位线、读写地址顺序、13354个有效word全部匹配。关键字`0x2000=8420e117`、`0xf0a4=aaaaaaaa`一致。没有改RTL或镜像；3项检查器测试含6类错误复制注入均PASS。仍不代表完整CPU网表连接等价或实板PASS。

关键入口：`SUMMARY.json`、`PLACEMENT_COMPARISON.json`、`SOC_CAPTURE_MAPPING.json`、`SOC_RAM_MAPPING_DELTA.json`、`SOC_SYNTHESIS_TIMING.json`。原VM、SYN/placed ADF和输入均保留在`A:/PDS-D750-p125-c10-integration-20261028/experiments/capture_fanout_r1`；SUMMARY记录SHA和归档路径。

只读复核，无EDA重跑：

```powershell
py -3 tools/run_c10_capture_fanout.py --inspect-soc
py -3 -m unittest discover -s tests -p test_c10_boot_init_audit.py -v
py -3 tools/summarize_c10_placement.py --baseline A:/PDS-D750-p125-c10-integration-20261028/experiments/boot_read_ports_r1/soc_synth_initialized_r1/prj_tasks/pnr_1/place_route/place.cgs --candidate A:/PDS-D750-p125-c10-integration-20261028/experiments/capture_fanout_r1/soc_synth_initialized/prj_tasks/pnr_1/place_route/place.cgs --min-worst-reduction-percent 20 --out evidence/C10_CAPTURE_FANOUT_20261029/PLACEMENT_COMPARISON.json
```

已核对两个终结ModelSim work库的清理清单：44文件、1668557字节，数量、求和和实际不存在一致；报告`evidence/EXPERIMENT_CLEANUP_REPORT_20261029_CAPTURE.json`。本轮不删除任何PDS物理数据库或失败证据。
