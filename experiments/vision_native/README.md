# 原native接口的专用Graph74候选

正式RTL不变。本目录将ADR-04的可维护单Tile图kernel接入原MMIO CDC、Camera reader/ingress、mirrors、tagged read engine、writer及DFL/NMS。原双Context/全局退休/feature与SPPF物理池不再出现在新候选的数据流中；所有74个算子仍实际计算并物化合法DDR结果。

实测与原始日志入口：`evidence/C10_VISION_NATIVE_20261030`。外部不可变源码为`A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_native_r1/native_r3/source`。旧r1/r2首因保留，不覆盖目录或复跑已通过项。

## 验证资格

- 两工具：128bit写桥接生产writer/DMA4DDR/uiFDMA及AXI DDR，含WSTRB、4KiB、背压、BRESP、Reset与Fence；MMIO异步复位、非法提交/ACK/重启fail closed。
- Verilator全图：raw RGB与静态模型SIM_ONLY初始化，原RTL预处理真实生成TILE4/resize；全部RAW/Quant/Activation、17,555,200B图输出及4条真实post记录核对。无TILE4/中间Golden预填。
- 新ID `50313701`，真实峰值256 MAC/周期，0x040返回容量256；隔离FreeRTOS仅适配ID和峰值，不更改数值Golden。构建通过不等于CPU执行通过。
- 完整SD装载为旧独立资格，新同次SD→新kernel、连续帧rearm和BOARD仍未完成。

## 可复现入口

现有结果只读查看，运行时必须使用新的attempt，不能覆盖已有目录。

```powershell
py -3 experiments/vision_native/run.py bridge-modelsim --attempt <new>
py -3 experiments/vision_native/run.py bridge-verilator --attempt <new>
py -3 experiments/vision_native/run.py native --attempt <new>
py -3 experiments/vision_native/run.py control-modelsim --attempt <new>
py -3 experiments/vision_native/run.py control-verilator --attempt <new>
```

`module-synth`、`soc.py synth/place`为本轮一次性资格门禁，绑定明确的通过源SHA。PDS模块/整机不复跑；需新实验时先更新独立输出根与资格身份。`soc.py place`只作Seed5/decon1筛选，不自动Route。

本轮唯一Place及Route已完成，不应再次运行。`physical.py --reuse-export`仅重核已有只读导出，不运行EDA。`route.py prepare/run`校验SHA后仅克隆并继续Route，不重综合/重Place；45分钟预算内307.672秒完成。`postroute.py audit/extract`仅核对现有Route和slow/fast时序；`timing`是已结束的只读PDS导出入口，拒绝覆盖目录。执行器原误用`_rte.adf`后缀，已保留原始FAIL及执行源码，再由实际`_route.adf`/Route=OK/成功marker/最终0严格核正；没有重跑Router。当前全局STA仍未签核，不生成bitstream。

原始前置引用声明仅在隔离副本中前移。K27尾部native32B对齐多读16B，显式初始化该静态padding为ZERO，未放宽物理地址检查；全部模型消费由原长度和数值检查约束。
