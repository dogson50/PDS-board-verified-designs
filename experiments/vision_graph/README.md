# 专用Graph74行复用候选

仅隔离工程。`vision_graph_kernel.sv`顺序复用已筛选M16 Tile；静态ROM由冻结Graph生成，Concat地址由RTL选择，不在宿主拼输入。`vision_vector_ops.sv`实现真实Add/MAX5/Upsample。正式C10及CPU/外设不改。

`run.py`默认revision1；当前通过revision2，外部目录`A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_graph_r1`。不可覆盖源快照及数据；新复现应选新的OUT，保留旧结果。

```powershell
py -3 experiments/vision_graph/run.py vector-prepare
py -3 experiments/vision_graph/run.py vector-verilator
py -3 experiments/vision_graph/run.py vector-modelsim
py -3 experiments/vision_graph/run.py graph-prepare --revision 2
py -3 experiments/vision_graph/run.py graph-verilator --revision 2 --attempt 3
py -3 experiments/vision_graph/run.py layer-prepare --revision 2
py -3 experiments/vision_graph/run.py layer-modelsim --revision 2
py -3 experiments/vision_graph/run.py graph-synth --revision 2
py -3 experiments/vision_graph/run.py summary --revision 2
```

`graph-extract`只解析现有成功PDS，不启动工具。本轮图级综合只执行一次；SNR文件名提取错误由此修复。Verilator首次因post数组展开上限编译失败，之后使用工具支持的unroll选项，原日志保留。

验证身份：SIM_ONLY_TILE4输入＋真实静态模型＋独立RAW/Quant/Activation＋实际生产DFL/NMS。中间Tensor完全由DUT写出。不是CPU/SD/shared AXI/CDC、原始Camera输入、整机综合、STA或BOARD资格。
