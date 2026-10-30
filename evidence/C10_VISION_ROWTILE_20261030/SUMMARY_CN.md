# 行复用Vision Tile：数值通过，r1不进入整机

**决策：KEEP行复用数据流；REJECT当前r1整机集成。** 本轮新增真实RTL和PDS证据，不改正式C10，不重试被否决路线，无整机综合/Place/Route。

```mermaid
flowchart LR
 SD[SD静态权重/Camera帧] --> DDR[现有DDR/共享DMA：未来适配]
 DDR --> LOAD[128bit逻辑突发 最大4KiB]
 LOAD --> A[16个1R1W Bank / 8行环形缓存]
 LOAD --> B[K最多2304 / OC16权重常驻]
 A --> MAC[局部M16 N16 / 128对精确MAC]
 B --> MAC
 MAC --> POST[INT32校正 / Bias移位饱和 / SiLU]
 POST --> PACK[4行TILE4聚合]
 PACK --> STORE[批量写回 / 最后响应后done]
 STORE --> DDR
```

**功能实证。** 冻结640 Graph74的op0/2/7/9/68作为模块边界回放，覆盖1×1/3×3、stride1/2、K27/32/288/2304、通道偏移、上下左右边界及不足16像素。独立整数卷积与原RAW/Quant/Activation共52480项一致；另测K1和有符号24bit溢出校正。ModelSim厂商APM 11.562秒、Verilator C++驱动1.281秒，11例的周期/字节/事务/CRC逐项一致。12行跨4个输入strip验证环形槽复用；RRESP、BRESP、非法地址被拒绝，中途reset后重跑正确。WDATA/命令稳定、4KiB边界、逐像素唯一、逐DDR字节/CRC及B返回后完成均检查。**只是逻辑传输+DDR BFM，未经过共享AXI/CPU/SD/CDC，不是新Full74。**

| 实测层片段 | MAC数 | 周期 | 输入/输出字节 | 读/写命令 | 全周期MAC利用率 |
| --- | ---: | ---: | ---: | ---: | ---: |
| op0，4行 | 552960 | 12150 | 82416 / 20480 | 22 / 6 | 17.78% |
| op2，4行 | 327680 | 4702 | 21056 / 10240 | 9 / 3 | 27.22% |
| op7，4行 | 1474560 | 10238 | 45632 / 5120 | 17 / 2 | 56.26% |
| op9，12行 | 4423680 | 23553 | 45632 / 15360 | 21 / 7 | 73.37% |
| op68，底部4行 | 2949120 | 24853 | 77888 / 1280 | 57 / 1 | 46.35% |

逐层边界回放会重载权重并丢弃前后空间的摊销；不能当整帧FPS。实测总payload/MAC为0.0138–0.1861B。突发长度逐项保存在RESULT.json；小Bias及4KiB尾部仍有短命令，未声称全部4KiB。

**唯一一次PDS，83.454秒。** PG2L200H -6 FBB676：LUT11366、FF3354、DRM61.5、APM163、LUTRAM0。综合网表63个RAM实际为60×36K+3×18K：输入环32DRM、权重14.5、输出15，均SIMPLE_DUAL_PORT、独立同步读写。输出被两组地址N9813/N10073复制为两份7.5DRM；未把理论可合并计成收益。128个APM是真实MAC，其余35个在顶层地址/配置/统计算术。50MHz综合估计Setup+0.684ns、Hold+0.619ns；关键路径stride2→N567/N583地址APM→line_bank[1].mem_0/ADDRB。不是布线后STA，模块1818个暴露信号也不是器件I/O可实现性证明。预设APM≤150未满足，因此不追加重EDA。原Compute的515APM/36572FF不含本原型RAM/传输，禁止直接相减冒充整机收益。

**系统判断。** 原C10的真实物理证据是：512个Compute APM pair跨列，已定位operand寄存器→APM的1024条边几何距离P95=958；DRM392.5接近容量上限；最佳Place297.40%、超100/200窗口82/21，旧诊断Route仍未连通。DMA层级占比不能独立证明主因。新原型消除shadow总捕获，用本地行Bank+权重常驻降低重复取数，尚无布局证据证明其局部性。地址乘法和输出端口复制是本轮新增的确定问题。

**模型/带宽选择。** 现有checkpoint仅有元数据SHA，当前文件未独立核验；80类YOLOv8n/bus参考不是face。推荐先适度缩小为320 YOLOv8n person方向，保留同类Conv/SiLU/DFL/NMS与已知INT8权重；新输入校准、10×10末层padding布局、描述符、检测grid及完整Golden必须重生并验证精度。640/416/320分别4.371/1.847/1.093GMAC；320减少75%MAC，权重不随分辨率缩小。若必须face，需真实训练权重及INT8精度，不选择没有可用权重/存在新depthwise算子的网络凭空许诺收益。

预测单/双/四N组640流量130.08/87.15/68.14MB，输入命令50200/26516/15414，平均1.90/1.97/2.16kB；均优于旧单Tile短patch预算204.89MB/1489650命令，但**不是当前C10实测流量**。每层物化且源跨OC仅读一次的理想参照约60.09MB，不是融合图的全局下界，也未证明61.5DRM能达到。320单Tile预测36.80MB、21794输入命令；640单Tile规划1.13–1.49FPS，320为3.85–5.04FPS，按300–600MB/s可用NPU带宽和0.5µs命令代价估算。视频442MB/s、CPU100MB/s只是预留假设，未做共享仲裁/视频欠载测试。640@5FPS至少437MAC/周期，单Tile256即使理想也不满足。双/四Tile只有分析模型，不能由MAC减少预测P&R成功。详见MODEL_CORRECTED.json，原漏算预处理/后处理的MODEL.json保留并已被取代。

**下一项只做静态地址步进原型**，替换已定位35个顶层APM中的运行时几何乘法，保持数据通路和Golden；不再新开寄存器/PE布局试错。运行时配置还缺大group_offset及权重/Bias尾地址回绕的生产级范围证明，本轮仅测试冻结合法层和未对齐负向；不得开放任意软件描述符。通过后仍需多段Concat view、非Conv算子、128→256bit共享DMA适配、整图新Full74和整机映射，再考虑同Seed唯一Place。裸机替代FreeRTOS不自动节省硬件，当前不迁移。

**交付差距。** 已有独立裸机CPU125/FatFs/真实SD/DDR全72378368B装载、动态双输入SIM_ONLY Full74及SD权重op0/负向证据，均不重跑、不拼接成同次PASS。尚缺同次装载→全模型、正式rearm/帧所有权、Camera预处理与真实结果HDMI、完整Route/多角STA/bitstream、新C10板级CoreMark/CPU/DDR/NPU。V1/CPU175/main和板卡未动。缓存0删除；1份2912005B仓库重复报告替为节选，完整外部原件SHA核对并保留，实际分配空间释放未单独量测。

源码及命令：`../../experiments/vision_rowtile/README.md`；模块映射：RAM_MAPPING.json；资源/协议/SHA：RESULT.json、SYNTHESIS.json。完整原始PDS VM/ADF/报告和仿真目录保留在`A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_rowtile_r1`。所有资格限MODULE/SYNTHESIS，当前SoC PPA未改变。
