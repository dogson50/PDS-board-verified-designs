# 正式地址 DATA/ZERO 窗口与模型生命周期

结论：复用生产 c10_payload 增加有界文件窗口接口。真实 CPU125/FatFs/SD 引脚/共享 DMA/DDR 模型在正式权重地址完成 133,632 字节 DATA/ZERO 重建、写响应与 CPU uncached CRC；两项故障均由固件拒绝。没有修改正式 RTL、PLL、FDC、NPU 或 Golden，没有新增 PDS/Route。

| 用例 | 耗时 | CPU周期 | SD数据word | 实际ZERO word | CPU CRC读word | AXI AW/B/AR |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| 正常 | 202.218秒 | 10434192 | 768 | 32640 | 33408 | 32646/32646/33408 |
| BRESP错误 | 106.984秒 | 5541052 | 128 | 0 | 0 | 1/1/0 |
| ZERO数据破坏 | 201.375秒 | 10434107 | 768 | 32640 | 33408 | 32646/32646/33408 |

源为完整 18,342,912B MODEL.SEG 的文件偏移 2,764,800：DATA512B → ZERO130560B → DATA2560B。C10 地址 0x04000000..0x040209ff，对应 CPU uncached 0x94000000、共享 DMA/DDR 0x14000000。CRC 34a13157；完整字节、边界guard、地址顺序、WSTRB数据及全部写响应检查通过。DDR fixture仍是1MiB low20-bit模型，但全部完整32bit请求有严格地址检查；不是全DDR容量证明。上轮8KiB传输样本是重定位窗口，本轮才保留此段原始地址及中间真实ZERO洞。

窗口接口在写入前验证目标、所有段、完整文件尺寸、源偏移/对齐/64bit边界、seek结果及位置；ZERO真实写入，CRC仍读取全部DDR字节。32项宿主测试通过，原脚本JSON只列24个旧名称的限制已在RESULT中明确；新增8项以run.log和输入/输出SHA验证，不为改元数据重复运行。实际FatFs宿主另外验证静态权重47,212,544B独立装载、Camera/scratch不被改写，随后Camera/scratch及再次Camera装载后全72,378,368B逐地址一致；权重CRC bf804191。宿主耗时24.047秒，不是CPU或SD RTL资格。

新非预加载INFERENCE_RUN FreeRTOS构建12.094秒通过：App141716B、Boot bundle143324B，应用末端0x84323580、余117376B，workspace末端0x842064f0低于stack_limit0x8420f000。此镜像尚未执行完整SD→Full74，不继承旧动态Full74资格。ELF、BIN、bundle、map、源码和日志SHA在RESULT及外部实验目录保留。归档前检查各原始日志SHA、独立完成文件、metrics一致性、固件大小/SHA与链接边界；一次归档前Python3.8不支持removeprefix的脚本错误已修复，未重跑仿真。

范围：RTL_DDR_MODEL、裸机CPU125和局部正式权重地址；本用例未执行NPU、FreeRTOS或全模型，不是BOARD。全模型54,035,456B ZERO初始化及72,378,368B CPU CRC仍待真实CPU/SD执行。当前测得CPU逐word清零/读回成本较大，不能盲目发起数小时全模型仿真或省略ZERO。

动态原图/零图FreeRTOS Full74复用既有证据：74/63均通过，CPU实际检测4/0；原图有独立数值Golden，零图只有输入响应资格。正式endpoint仍one-shot；已验证两代op0/op1的隔离supervisor不能升级为完整两帧或正式rearm API。下一步以当前窗口API落实应用的静态权重/帧数据所有权，再补受控完整软件执行；不重试已REJECT的Folding/serial-retire/Operand Groups/DMA owner。

物理参照保持LUT102318/FF100719/DRM392.5/LUTRAM9521/APM569，Place297.40%、超100/200窗口82/21。旧Route40分钟中止仍28898未布线/81734过用；Route、多角STA、bitstream、BOARD均未通过。已证实计算输入→APM远距及累加/输出通信代价，未取得唯一Router阻塞网因果。两行Folding虽减APM256，却增加LUT11380/FF23452且Place491.58%，不重试；没有新架构资格，不启动EDA。

复现：`py -3 tools/run_c10_segment_window.py prepare`、`build`、`run --case nominal`、`run --case bresp`、`run --case zero_corrupt`、`host`、`archive`，均只在新隔离输出目录执行；不变输入直接复核现有RESULT。原始目录为`A:/PDS-D750-p125-c10-integration-20261028/experiments/deployment_r1/segment_window_r1`。开始盘余A/C/D为227535368192/44288856064/80172244992B；仅7个已结束FreeRTOS benchmark对象列入清理，实际删除及保留SHA另见EXPERIMENT_CLEANUP_REPORT_20261030_SEGMENT_WINDOW.json。
