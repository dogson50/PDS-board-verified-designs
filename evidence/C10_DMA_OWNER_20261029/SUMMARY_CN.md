# 共享 DMA 写 owner：REJECT

CPU125/NPU50、NPU=1、完整74算子目标不变。唯一隔离候选在模块阶段止损，正式RTL未替换，没有新增Full74、整机综合、Place或Route。Operand Groups已由本地提交`1d5942d`封存并REJECT。

## 实际实验

假设：在原grant边界锁存5bit one-hot owner，用AND/OR替代256bit WDATA、32bit WSTRB选择，不加数据流水级，不改变DDR事务或调度周期。保留原编码owner、FIFO、仲裁、take、BRESP及Fence。

ModelSim相同激励对照均PASS：38命令、361 grants、161648检查、1244次W背压、244760次owner/AXI检查、1640次延迟Fence检查；覆盖CPU/SD/NPU并发、RRESP/BRESP注错、错误隔离恢复及reset。新增断言检查WVALID等待期间WDATA/WSTRB/WLAST稳定。运行1.766/1.687秒，使用完成文件与严格退出门禁；不覆盖视频W0/W3，不等于新Full74或实板PASS。前两次缺依赖的elaboration失败日志保留，未当作RTL故障。

PDS 2025.2 ADS、PG2L200H-6、8线程；两边输入及约束相同，仅候选选择逻辑不同：

| 模块口径 | LUT | FF | DRM | LUTRAM | APM | 耗时秒 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 默认clients、NPU=1 baseline | 5443 | 7881 | 37 | 0 | 0 | 35.359 |
| 同口径candidate | 5475 | 7886 | 37 | 0 | 0 | 34.906 |
| **实际SoC参数baseline** | **3976** | **5575** | **25** | **16** | **0** | **28.344** |
| **实际SoC参数candidate** | **4122** | **5596** | **25** | **16** | **0** | **27.812** |

实际配置下WDATA cone从399→512个primitive、深度上界3→2；WSTRB从35→64、深度仍2。候选owner映射为21个FF，CPU125模块同域综合Setup +1.132→+1.104ns。少一级逻辑没有形成资源、扇出或时序净收益，宽总线和宏位置需求也没减少。**REJECT，不进入后续整机实验。** 模块时序不是整机STA结论；完整网表和RAM映射均保留。

## 物理根因：已证实与未证实

- 已证实：Window11 `(522,1140)..(569,1217)`及计算热点存在DRM/APM满占位。Operand→APM已定位子集P95距离958，APM→shadow约238，说明输入分发与宏聚集值得优先处理；覆盖率和原始数据见既有`C10_PHYSICAL_ARCHITECTURE_20261029/CONNECTIVITY.json`。这还不是具体Router阻塞网的充分证明。
- 本轮三路FIFO DRM→DMA mux的768条直接连线全部定位，几何P95 187、最大240。Chain Writer经组合DMA到CDC FIFO的256bit数据+32bit掩码端点全部定位，P95 271、最大306；后者是**多级路径端点下界，不是单网或布线路长**。
- 例：`chain_writer/dmem_doreg[0]` `(579,1230)`经mapped LUT `u_dma/N524_78`到`u_ddr_axi_cdc/u_w/u_fifo/mem_134_x2x4` DI3（payload bit33，packed别名`ram32x2D`）`(597,1327)`，端点距离115。mux LUT缺精确packed坐标，未推算补齐。
- `ddr_write_mode[0]/[1]`驱动FF位于`(507,1266)/(537,1255)`，各12负载；解码网`_N710093/_N710123`各64负载。负载位于热点不等于驱动位置或拥塞因果。
- 已逐bit证明NPU payload由Chain Writer直接穿过层级绑定到DMA，另一个事务仲裁器控制grant/take，综合后未保留第二个大payload选择器。不能依据“DMA55%”继续增加全宽流水或复制。
- 旧诊断Route未导出具体blocked-net清单，因此DMA不是已证实的首要长距离根因。当前优先级：计算输入分发及APM/DRM聚集，其次DMA/计算/写回交界，单纯owner解码已否证。

## Folding与CDC边界

512个pair共用feed/first，未找到一半PE天然空闲的证据。APM内部反馈保存累加状态，简单交替不能保存两个独立和；完整K replay按最大K=2304、每拍1024bit需294912字节缓冲，理论容量即约64个DRM，尚未计端口/打包。逻辑27648bit快照也不会随APM减半自动消失。下一项应先证明小Tile跨完整K重读/状态切换能减少物理通信和宏占位；不直接砍半阵列、不再做Operand Groups。

时钟、FDC及正式CDC未改。NPU IRQ经两级同步，CPU→DDR FIFO payload Hold仍需发布指针/所有权稳定证明；RGMII Gray指针MSB可与binary MSB等价合并，不能因此误判协议。首级同步约束、总线skew、工具属性识别及IO仍未最终验收，不加整域false path。

## 整机与交付判断

现有较优参照仍为`capture_fanout_r1/soc_synth_initialized`：LUT102318、FF100719、DRM392.5/415、LUTRAM9521、APM569。Place最坏297.40%、82个>100%窗口、21个>200%窗口、线长2499214。旧唯一诊断Route在2408.844秒中止，28898未布线、81734过用，既非Route PASS也非最终自然FAIL。

Placed粗Setup：CPU +0.591ns、NPU +1.399ns、NPU→CPU −0.233ns、RGMII→ref −0.891ns；CPU→DDR快角Hold −1.687ns。没有routed多角WNS/TNS验收。Boot INIT已静态解码核对；CPU/FreeRTOS Full74仅SIM_ONLY，CPU原生SD512B三项闭环仅RTL_DDR_MODEL，不能继承为BOARD。

**下一步修改架构，不Route。** 最短交付顺序：能减少计算区通信/宏聚集的单一候选→模块验证/映射→新Full74→整机资源/Boot INIT→同Seed Place→具备物理收益后报告Route预算→Route/多角STA、CDC/IO→同源bitstream→获准板级CPU/DDR/CoreMark/NPU验证→完整SD payload与真实摄像头预处理/NPU画框。现阶段仍缺Route PASS、真实STA、bitstream和全部C10实板证据；历史V1资格独立。

## 证据与复现

`ARCHIVE_INDEX.json`记录源码快照、原始日志、RAM映射、模块VM/ADF/SNR、现有物理输入及SHA；大型逐bit连线数据保存在外部`shared_dma_owner_r1/archive/CONNECTIVITY_RAW.json`，Git保留摘要与哈希。`DIRECTED.json`和`MODULE_*_SOC_CONFIG.json`为本轮原始结果入口。清理仅四个已结束ModelSim work库，56文件/5923727字节，逐文件SHA、删除数、字节数与实际不存在复核一致，见仓库`EXPERIMENT_CLEANUP_REPORT_20261029_DMA_OWNER.json`。

复现时使用新目录，禁止覆盖本轮证据（模块综合先通过directed）：

```powershell
py tools/run_c10_dma_owner.py prepare --root A:/<fresh-experiment> --evidence A:/<fresh-evidence>
py tools/run_c10_dma_owner.py directed --root A:/<fresh-experiment> --evidence A:/<fresh-evidence>
py tools/run_c10_dma_owner.py synth-baseline --soc-config --root A:/<fresh-experiment> --evidence A:/<fresh-evidence>
py tools/run_c10_dma_owner.py synth-candidate --soc-config --root A:/<fresh-experiment> --evidence A:/<fresh-evidence>
```
