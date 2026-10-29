# 生产固件分离静态权重与帧数据

结论：KEEP 软件装载改动。生产 npu_service 现在调用与宿主验证完全相同的 c10_payload 模型分区入口，依次校验静态权重、初始Camera和scratch。权重只有全区CRC成功后才置ready；所有分区成功才允许推理。已有 execution_started 和 PAYLOAD_READY 防护保留，尚未开放下一帧/rearm API；没有修改正式NPU RTL或重新运行PDS。

| 分区 | C10起点 | 长度 | CRC | 语义 |
| --- | --- | ---: | --- | --- |
| 静态权重/Bias及其中ZERO | 0x04000000 | 47212544B | bf804191 | 首次成功后常驻，不包含scratch |
| SD初始Camera | 0x02800000 | 2764800B | 4b2b75e3 | 固定SD种子图，不是实时Camera接口 |
| scratch | 0x02aa3000 | 22401024B | 12487262 | 实际写零、CPU uncached读回，不假定上一帧可复用 |

分区长度、CRC及687项段表均可从冻结MODEL.BIN逐字节重新生成，compact仍18342912B、逻辑总长72378368B，未复制18MB文件或重新生成卡镜像。每次调用继续执行全文件尺寸、目标地址、段表、seek及64bit源范围检查，DMA完成/Fence与逐DDR字节CRC不变。模型全范围仅使用0x92800000..0x96d067ff的uncached别名，不使用0x98000000..0x9bffffff cached区；fence只保证顺序。

实际FatFs宿主25.500秒PASS：先加载权重并证明Camera/scratch仍A5，再加载Camera和真实ZERO scratch，随后再次Camera；整个72378368B与原密集文件逐字节一致。另验证非法分区写前拒绝、权重及Camera物理数据破坏均CRC拒绝；原整模型正常/DATA破坏/ZERO破坏仍通过。32项通用loader回归0.579秒通过。虚拟FAT仍是宿主SD后端，不升级为RTL或实板资格。

新非预加载INFERENCE_RUN FreeRTOS12.765秒构建PASS：ELF720704B、App142484B、XSFWDDR1 bundle144092B；应用区剩116608B，workspace/stack边界通过。与前一镜像相比App增加768B。输入、生成表、ELF/BIN/map、工具版本及SHA见RESULT.json和外部model_lifecycle_r1目录。新镜像未执行完整CPU/SD→Full74，不能继承旧动态Full74为本镜像PASS。

连续帧最短接入仍为：消费本帧结果→禁止新提交→共享DMA/MMIO/IRQ完全排空→仅endpoint双域及post/片上缓存reset/release→generation确认→软件释放execution_started→更新Camera及初始化scratch→重装片上权重缓存→新帧。DDR静态权重可保留；原实际两代op0/op1已证明该区无写且CRC保持，但不是完整两帧或摄像头所有权证明。异常保持fail-closed，不能清一次软件标志就start。

本轮真实RTL数据装载证据见`../C10_SEGMENT_WINDOW_20261030/SUMMARY_CN.md`，133632B正式地址DATA/ZERO、BRESP与CRC拒绝均PASS。完整模型CPU/FreeRTOS装载仍阻塞于尚未完成全量实际SD传输/初始化/读回联合运行；当前ModelSim逐word清零与CRC成本很高，需要复用或加速合格仿真执行，不能省略物理字节或伪造CRC。正式rearm、完整两帧、实时Camera预处理/画框仍待验证。

物理状态没有改善：fanout128仍为较优392.5DRM/569APM参照，Place297.40%，旧Route中止；Folding等已拒绝方案不重试。后续候选必须同时压低状态及远距互连代价，现无可信新候选或Route资格；多角STA、同源bitstream和实板均PENDING。CPU125/NPU50、ENABLE_NPU=1、Cache及全部外设保留。

复现：`py -3 tools/run_c10_model_lifecycle.py`，已有结果不可覆盖，未变输入直接核对SHA与RESULT。白名单只处理本阶段7个已结束benchmark对象，见`../EXPERIMENT_CLEANUP_REPORT_20261030_MODEL_LIFECYCLE.json`；共享ModelSim库、全部成功/失败与PDS/Golden保留。上一RTL窗口里程碑392885f。
