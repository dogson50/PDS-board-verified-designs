# 行复用Tile快速Pareto筛选

正式RTL不变。4个独立源快照使用同一640参考模型fixture、50MHz、PG2L200H-6/FBB676和PDS2025.2。`run.py`拒绝覆盖既有阶段日志、验证fixture SHA，并在综合前检查ModelSim厂商APM与Verilator C++的20例精确标记一致。

复现：`py -3 experiments/vision_rowtile_pareto/run.py prepare`；随后对候选分别执行`verify --candidate NAME --engine modelsim`、`verify --candidate NAME --engine verilator`、`synth --candidate NAME`；最后`compare`。已完成实验不能原地重跑，需显式新外部实验根目录/版本。

结果见`evidence/C10_ROWTILE_PARETO_20261030/COMPARISON.json`。完整工具数据库、源快照与日志在外部`experiments/vision_rowtile_pareto`。`inventory.py`只读解析冻结整机VM，核对APM569/DRM392.5，不重新综合。

M16组合版是下一图级适配选择；M8仅作面积/吞吐备选。层输入来自冻结参考边界，未接CPU/共享AXI/CDC，不能记为Full74、SoC物理或实板通过。
