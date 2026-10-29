# 两行 Folding 完整功能门禁

**Full74与整机综合PASS；唯一同Seed Place物理恶化，候选REJECT，不Route。** 最坏297.40→491.58%、线长+10.9085%、超100窗口82→87；正式RTL未替换，全部成功/失败证据保留。最终裁决见`../C10_FOLDED_MAC_FEEDBACK_20261030/SUMMARY_CN.md`。功能仿真为CPU/UI170、NPU100，物理目标为CPU125/NPU50。

| 项目 | 实测 |
| --- | ---: |
| 编译 / 前缀 / Full74耗时 | 76.109 / 86.110 / 592.343秒 |
| 算子 / 卷积 / 检测 | 74 / 63 / 4 |
| RAW、quant、activation各自逐值检查 | 15,097,600 |
| DDR输出验证字节 | 17,555,200 |
| 硬件周期 | 9,393,234，基线5,336,941，增加76.0041% |
| DDR AW / B / AR | 18,430 / 18,430 / 43,533 |
| region1实际同周期读写覆盖 | 31 |

AW比基线18,440少10次，未将事务数固定为Golden；真实字节、全数值结果、顺序、响应配平、全部原端口/生命周期/覆盖断言通过。新旧日志ARCH17_UI bin16/17乘32字节的同口径NPU状态窗口统计完全相同：写40,198,400字节、读25,025,088字节（旧日志`../C10_DEPLOYMENT_20261029/DYNAMIC_ORIGINAL.log`）。支持没有额外DDR重放流量，不是CPU/视频全系统带宽或期限证明。逻辑包计数peak1024保持旧接口合同，实际Folding硬件峰值512 products/cycle，不能宣传为1024。NPU50下9,393,234周期约187.865ms仅为等周期换算，不是板测延迟或FPS。

## 先定位，再补激励

仅暂停output1包消费者的r4在88.734秒明确FAIL：51,200包及前三算子数值正确，但overlap=0。未继续Full74。其失败源、日志、模型/链接库及SHA保留于`../C10_FOLDED_LOCAL_CONSUMER_20261030`和外部实验目录。

复用失败模型只读观察53.125秒，证明两个实际Bank曾同时就绪；Tile41已读完231个NPU周期后Tile42才开始写，因此之前的mirror包反压不足以形成并发。记录见`../C10_FOLDED_LOCAL_CONSUMER_20261030/read_only_timeline/DIAGNOSIS.json`。这是仿真生产/消费时序的根因，不是FPGA拥塞唯一成因证明。

r5仅在隔离验证环境双向门控像素消费者valid/ready：Tile41保持到Tile42实际写入后释放，实际延迟296周期，上限10,000周期；生产信用条件42<41+2允许Tile42执行。没有force、丢包、修改数据、Golden或放宽原断言。51,200包、像素/包稳定性、真实重叠先通过，再复用同一可执行文件完成一次Full74。原始失败不回写为PASS。物理综合使用原始生产prefix，不综合测试消费者延迟。

## 资源与下一步

复用同源模块PDS：APM515→259，LUT14,151→25,607，FF36,572→60,337；DRM/LUTRAM仍0，Shadow27,648不变。新增FF、MUX及48bit反馈的物理代价尚未获验证；不是模块数字相加后的整机资源结论。

整机PDS综合892.266秒通过：LUT113,698（+11,380）、FF124,171（+23,452）、DRM392.5、LUTRAM9,521不变，APM313（-256）。实际RAM层级变化0组，无补偿性DRM重映射。CPU125/NPU50同域Setup估计分别+0.592/+8.994ns；DDR/IO Hold等仍存在估计违例，不是STA PASS。原始VM/ADF/SNR及输入SHA见`../C10_FOLDED_MAC_FEEDBACK_20261030/SOC_SYNTHESIS.json`、SOC_RAM_MAPPING.json、SOC_TIMING.json。

综合网表Boot INIT核对13,354个有效字、I/D数据lane及14bit有序地址，通过`BOOT_INIT_AUDIT.json`；入口0x2000和末尾0xf0a4实际非零内容匹配，64KiB逻辑容量不缩减。该审计不替代CPU完整读响应/板级验证。

唯一Seed5/decon1 Place已完成，同约束、无Seed扫描。全局物理恶化后REJECT，不重Place、不Route。静态权重/Camera仍SIM_ONLY，不能转称整模型SD或实板PASS。当前仅清理已结束r5的262个可重建对象、180,635,411逻辑字节；可执行文件/生成源/r4失败及PDS全保留，见`../EXPERIMENT_CLEANUP_REPORT_20261030_FOLDED_FULL74.json`。

复现入口：`py -3 tools/run_c10_folded_local_consumer.py <prepare|compile|probe|run> --retirement-trigger`。已有目录拒绝覆盖，不重跑不变PASS。PREPARED.json保存RTL/固件/数据/ROM SHA及命令，FULL74_RESULT.json及full74_run.log为最终结果；外部可执行文件、生成源和数据库位于`experiments/folded_mac_feedback_r1/full74_local_retirement_r5`。
