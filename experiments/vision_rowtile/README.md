# 局部行缓存 Vision Tile 原型

唯一隔离候选：`A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_rowtile_r1`。
源码位于本目录，正式NPU/CPU/外设不改。

假设：从现有TILE4 DDR布局按四行/通道组进行最长4KiB、不过4KiB边界的搬运，
输入只在每个OC16组扫描一次；16个1R1W行Bank映射连续16个输出位置，
支持stride1/2，无RAM复制。完整K权重本地常驻，16×16 MAC和串行像素量化，
四行输出重排后批量写回，完成必须等待写响应。

原型仅做实际层的模块回放，输入来自冻结参考张量，RAW/Quant/Activation由独立oracle检查。
不是CPU整机、Full74、最终人脸模型、P&R或BOARD资格。
功能预算：ModelSim和Verilator各120秒运行；编译各300秒；通过后一次模块PDS≤600秒。
止损：任何数值/地址/端口/稳定valid/重复丢失/Fence/错误响应失败不能升级；
综合若DRM>80、APM>150、LUT>18000或出现严重50MHz组合路径，则REJECT本原型。
即使模块通过，也必须先完成其余算子/分段view集成和新Full74，不能直接整机Place。

结果：双工具52480项真实层数值、12行环形复用及三项负向PASS；PDS实测
LUT11366/FF3354/DRM61.5/APM163/LUTRAM0。APM超过150门槛，r1不进入整机。
完整结论、原始网表与报告SHA见`../../evidence/C10_VISION_ROWTILE_20261030/SUMMARY_CN.md`。

原始r1输入/日志保留，r2只增加12行复用和突发统计；RTL SHA相同，仅一次综合。

```powershell
py -3 experiments/vision_rowtile/run.py prepare --fixtures 2
py -3 experiments/vision_rowtile/run.py modelsim --attempt 2 --fixtures 2
py -3 experiments/vision_rowtile/run.py verilator --attempt 2 --fixtures 2
py -3 experiments/vision_rowtile/run.py synth
py -3 experiments/vision_rowtile/analyze.py
```

已有目录/完整manifest拒绝覆盖。复现应在新的隔离OUT目录调整路径；不得重复执行已完成综合。
实际r1综合发生在r2补充统计之前，四个RTL/ROM输入SHA完全相同，原始驱动与日志均已归档。
