# 两行 Folding 完整功能门禁

**Full74 PASS，尚非整机综合、Place、Route 或 STA PASS。** 唯一两行 APM Z反馈候选未再改动；正式RTL未替换。功能仿真为CPU/UI170、NPU100，物理目标仍CPU125/NPU50。

| 项目 | 实测 |
| --- | ---: |
| 编译 / 前缀 / Full74耗时 | 76.109 / 86.110 / 592.343秒 |
| 算子 / 卷积 / 检测 | 74 / 63 / 4 |
| RAW、quant、activation各自逐值检查 | 15,097,600 |
| DDR输出验证字节 | 17,555,200 |
| 硬件周期 | 9,393,234，基线5,336,941，增加76.0041% |
| DDR AW / B / AR | 18,430 / 18,430 / 43,533 |
| region1实际同周期读写覆盖 | 31 |

AW比基线18,440少10次，未将事务数固定为Golden；真实字节、全数值结果、顺序、响应配平、全部原端口/生命周期/覆盖断言通过。逻辑包计数peak1024保持旧接口合同，实际Folding硬件峰值512 products/cycle，不能宣传为1024。NPU50下9,393,234周期约187.865ms仅为等周期换算，不是板测延迟或FPS。

## 先定位，再补激励

仅暂停output1包消费者的r4在88.734秒明确FAIL：51,200包及前三算子数值正确，但overlap=0。未继续Full74。其失败源、日志、模型/链接库及SHA保留于`../C10_FOLDED_LOCAL_CONSUMER_20261030`和外部实验目录。

复用失败模型只读观察53.125秒，证明两个实际Bank曾同时就绪；Tile41已读完231个NPU周期后Tile42才开始写，因此之前的mirror包反压不足以形成并发。记录见`../C10_FOLDED_LOCAL_CONSUMER_20261030/read_only_timeline/DIAGNOSIS.json`。这是仿真生产/消费时序的根因，不是FPGA拥塞唯一成因证明。

r5仅在隔离验证环境双向门控像素消费者valid/ready：Tile41保持到Tile42实际写入后释放，实际延迟296周期，上限10,000周期；生产信用条件42<41+2允许Tile42执行。没有force、丢包、修改数据、Golden或放宽原断言。51,200包、像素/包稳定性、真实重叠先通过，再复用同一可执行文件完成一次Full74。原始失败不回写为PASS。物理综合使用原始生产prefix，不综合测试消费者延迟。

## 资源与下一步

复用同源模块PDS：APM515→259，LUT14,151→25,607，FF36,572→60,337；DRM/LUTRAM仍0，Shadow27,648不变。新增FF、MUX及48bit反馈的物理代价尚未获验证；不是模块数字相加后的整机资源结论。

现在仅取得一次同源整机综合资格：核对正确Boot INIT、实际RAM实例、LUT/FF/APM净变化；合格后唯一Seed5/decon1 Place。无系统性拥塞/线长/时序收益即REJECT，不Route。静态权重/Camera仍SIM_ONLY，不能转称整模型SD或实板PASS。

复现入口：`py -3 tools/run_c10_folded_local_consumer.py <prepare|compile|probe|run> --retirement-trigger`。已有目录拒绝覆盖，不重跑不变PASS。PREPARED.json保存RTL/固件/数据/ROM SHA及命令，FULL74_RESULT.json及full74_run.log为最终结果；外部可执行文件、生成源和数据库位于`experiments/folded_mac_feedback_r1/full74_local_retirement_r5`。
