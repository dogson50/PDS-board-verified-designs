# YOLOv3-tiny INT8 主机参考

本轮固定 **320x320 RGB、80 类 YOLOv3-tiny**，完成原始模型读取、FP32 导出、
校准量化、三张固定图片推理和检测结果复现。没有执行 FPGA YOLO inference。

## 来源与转换

- Darknet revision：f6afaabcdf85f77e7aff2ec55c020c0e297c77f9。
- cfg：cfg/yolov3-tiny.cfg；将输入 416 改为 320，其余拓扑/anchors/classes 不变。
- 权重：https://pjreddie.com/media/files/yolov3-tiny.weights。
- 权重 SHA256：dccea06f59b781ec1234ddf8d1e94b9519a97f4245748a7d4db75d5b7080a42c。
- Darknet 仓库 LICENSE 明确声明 public domain；权重与样例图片来自同一作者的
  发布站点/仓库，没有额外独立许可文件。本仓库保存来源/hash 和小型参考结果，
  不再分发模型或图片。
- Python 依赖全部固定在 verification/yolo/requirements.txt，安装到独立
  .build/yolo-python，不影响 micro_speech 的依赖。

导出器使用 ONNX 标准 Conv/LeakyRelu/MaxPool/Resize/Concat/Identity；BN 按
原始 Darknet 的 sqrt(variance)+1e-6 折叠。原始 C 实现直接接收同一预处理
tensor，比较两个输出 head：三张图片最大绝对误差低于 **5.1e-5**。
原始 C 对照独立于 ONNX 导出器，避免只验证自己生成的图。

量化固定为 **QDQ、signed INT8、weight 按 output channel 对称量化、activation
按 tensor 对称 MinMax 量化**。量化的目标算子为 Conv；host graph 的其他算子
衔接及检测 decode/NMS 仍可使用 FP32，不能称为已经部署的纯整数 accelerator。
导出的 scales/zero-points 全部记录在生成的 deployment.json。

## 固定输入和 Golden

图片来自同一 pinned Darknet revision：data/dog.jpg、data/person.jpg、
data/horses.jpg；SHA256 已在脚本和
[检测结果](../verification/yolo-host-reference.json) 固定。预处理采用 Pillow
BILINEAR、RGB、320 letterbox、padding=128、除以 255；检测阈值 0.25，
逐类别 NMS IoU 阈值 0.45。类别 ID 为 COCO 0-based 顺序。

三张图同时用于校准和 golden 回归，这是转换/量化流程的确定性测试，**不是独立
精度评估数据集**。INT8 与 FP32 的置信度/候选框存在差异，全部保留在 reference
JSON，不将差异隐藏成“完全一致”。重跑要求 detection 类别/数量一致，置信度
误差 <1e-4、框坐标误差 <0.05 pixel（针对固定 host golden，不是与 FP32 比较）。
真实应用仍需独立 calibration/evaluation 数据、mAP 与目标场景验证。

## 内存、算子与带宽

| 项目 | 数据及边界 |
| --- | --- |
| 原始权重文件 | 35434956 bytes，含 FP32 参数和 Darknet header |
| FP32 ONNX | 35401815 bytes |
| INT8 QDQ ONNX | 8930064 bytes |
| 原始 INT8 conv weights | 8845488 bytes |
| 32-byte 对齐 OHWI weights | 8845504 bytes |
| Folded INT32 bias | 14776 bytes 的规划值，quantization scales 另计 |
| Convolution MAC | 1646438400 / frame |
| 计划 INT8 live activation peak | 2048000 bytes，不含 scratch/DMA/双缓冲 |
| 最少规划 traffic | 18853588 bytes/frame，inputs+outputs+weights 单次传输下界 |

host 的实际执行包含 FP32/QDQ buffers，上表 activation/traffic 是面向未来
全 INT8 执行计划的 lower bound，不是 ONNX Runtime 实测峰值或 DDR 实测带宽。
每层 shape、lifetime、权重 offset、quantization、MAC 和最少 read/write bytes
由脚本输出到 .build/yolo/deployment.json。weights-ohwi.bin 为后续 tiled conv
准备连续 channel lanes；未宣称该布局已经在 FPGA 使用。

MAC 最重是 layer 12 与 21，共占 50.15%；最少 traffic 排名前几层为 12、1、0、
10、14，说明 pooling/大分辨率早期层也可能受带宽限制。若假设 10 FPS，单次
payload 搬运下界约 188.5 MB/s，还未计 bias/scales、重读、临时 im2col 和仲裁。
64 KiB TCM 和 16 KiB DCache 都不能承载完整模型；使用冻结的外部内存窗口与
分块复用，参见 [内存接口规划](final-memory-map.md)。

## 复现与下一步

```bash
bash verification/yolo/run_host.sh
```

要求 YOLO_HOST_INT8_GOLDEN_PASS 和 YOLO_DARKNET_CROSSCHECK_PASS。首次准备会
下载约 35 MB 权重与隔离 Python 依赖，并构建 CPU-only Darknet；不需要 GPU。
源文件、ONNX、图片、packed weights、numpy 数据及构建产物均留在 .build/。

上板后直接沿这套固定图接 DDR/accelerator/IO；下一项软件工作是将仍为 FP32 的
算子衔接、requantization、decode/NMS 逐个映射到板端实现并与 golden 比较。
DOT4 kernel 的 2.72–3.54x cycle 收益不能直接当作整网 speedup 或 FPS。
