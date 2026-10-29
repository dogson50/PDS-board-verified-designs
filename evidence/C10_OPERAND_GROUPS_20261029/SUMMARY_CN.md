# B Operand分组：唯一物理候选

每个16行mesh的B采样寄存器改为四份同沿副本，各驱动4行，保留所有512个MAC pair、515个compute APM、27648个shadow。额外MUX级、DDR流量、计算周期均为0；潜在代价是上游采样网络和时钟/使能负载增大，不能预先承诺布局收益。

| 验证级别 | 真实结果 |
| --- | --- |
| 定向功能 | 17命令、9673周期、7384 feed、512结果、293输出停顿；三模式、K1..2304、reset及反压与原版逐周期一致 |
| PDS模块综合 | 123.563秒；LUT14151→14267、FF36572→38108、LUTRAM0/DRM0/APM515不变；1536个新分组FF保留 |
| 模块估算时序 | NPU50慢角Setup +10.788ns、Hold +0.619ns、估算Fmax108.5541MHz；不是物理STA |
| 新Full74 | 编译97.953秒、运行560.141秒；74算子/63卷积/4检测，17555200字节PASS |
| 同源功能对照 | 全74项及最终标记相同；硬件5333296周期、CPU5335458周期、DDR AW/B/AR=18406/18406/43447；run.log SHA相同 |
| 整机综合 | 948.266秒；LUT102620（+302）、FF102274（+1555）、DRM392.5/LUTRAM9521/APM569不变，RAM层级变化为0 |
| 整机实际负载 | 512pair/1024个B端口匹配256驱动、每个4负载，新增1536FF全部保留 |
| Boot INIT | 48RAM、13354有效word、位线与地址绑定通过；镜像未变，非网表CPU或实板PASS |
| Place | Device Map87.860秒PASS，唯一同Seed5/decon1 Place进行中；物理收益未定 |
| Route/STA/bitstream/BOARD | 未运行，禁止继承fanout128中止Route或旧V1资格 |

Full74沿用r13/r17的真实CPU/FreeRTOS/共享DMA平台与Golden输入，测试时钟CPU/UI170、NPU100；属于SIM_ONLY，不是CPU125/NPU50物理时钟验收。未预加载参考答案。第一轮定向测试误请求被原版断言禁止的accumulate/defer，失败日志原样保留，修正激励后才PASS，未改正式RTL或Golden。

证据：[定向结果](DIRECTED.json)、[模块结果](MODULE_SYNTHESIS.json)、[Full74逐项对照](FULL74_COMPARISON.json)、[整机综合](SOC_SYNTHESIS.json)、[RAM逐实例](SOC_RAM_MAPPING.json)、[端口连线](SOC_OPERAND_CONNECTIVITY.json)、[INIT](BOOT_INIT_AUDIT.json)、[时序估算](SOC_TIMING_ESTIMATE.json)、[原始产物索引](SOC_ARTIFACT_INDEX.json)、[源文件及SHA](SOURCE_INDEX.json)。实际源码、模块SNR/VM、Full74可执行文件和整机工程位于`A:/PDS-D750-p125-c10-integration-20261028/experiments/operand_groups_r1`；原正确INIT及fanout128工程不变。仅清理可重建编译对象，保留可复跑的`obj/sim`及生成源码。

复现入口为`tools/run_c10_operand_groups.py`，新目录只创建一次；`--prepare --simulate`→`--synth`→`tools/run_c10_single_stripe.py --stage full74`（参数见FULL74_RESULT）→`--archive-full74`→`--soc-synth`。同源通过的阶段不重复运行。整机分组/资源/INIT通过后仅同Seed5/decon1一次Place，本轮不再Route。
