# 真实CPU/FatFs/SD分段模型片段

**PASS：RTL_DDR_MODEL，裸机CPU指令执行；不是完整模型、FreeRTOS任务、C10算子或BOARD资格。** 复用生产`c10_payload.c`、`ff.c`、`diskio.c`、`sdio.c`及冻结正确Boot/Cache/SD/DMA RTL，无正式RTL修改。

真实MODEL.BIN中连续1536字节：1024字节静态权重，随后512字节必须初始化的零洞。FAT16文件故意放在非连续簇4→6，真实SD引脚命令/数据/CRC经过控制器，元数据走PIO、权重走W2 DMA，ZERO由CPU实际写入。DDR预先填a5，CPU uncached读回计算CRC；逐字节及两端保护区另由测试平台核对。源MODEL、片段、固件、RTL、命令及日志SHA见RESULT/PREPARED。

| 结果 | 正常 | BRESP故障 | ZERO破坏 |
| --- | ---: | ---: | ---: |
| 耗时秒 | 106.656 | 101.063 | 109.250 |
| CPU/UI周期 | 5527162 | 5357330 | 5527051 |
| SD扇区 | 6 | 4 | 6 |
| payload DMA | 2 | 1 | 2 |
| 有效CPU清零word | 128 | 0 | 128 |
| CPU DDR读回 | 1536 | 0 | 1536 |
| AXI AW/B | 130/130 | 1/1 | 130/130 |
| 判定 | CRC及字节一致 | 固件拒绝且停止后续装载 | CPU CRC拒绝 |

注：周期和所有计数以各case JSON为准。故障注入不是预置CPU结果：BRESP经DMA/SD驱动/FatFs逐层返回错误；ZERO在真正清零完成、首次DDR读回开始时翻转一个字节，由原生产CRC检测。缺完成文件、Fatal、timeout和非零退出均FAIL；每case240秒/800万周期上限，只编译一次RTL供三项复用。

## 地址与容量范围

| 层级 | 本次地址 |
| --- | --- |
| C10 payload偏移 | 0x04020600..0x04020c00 |
| CPU uncached | 0x94020600..0x94020c00 |
| 共享DMA/DDR控制器 | 0x14020600..0x14020c00 |
| 1MiB模型存储索引 | 0x20600..0x20c00 |

区间为左闭右开。模型低20bit索引不代表全容量DDR验证；所有请求地址、长度、有效WSTRB及边界另有断言。PREPARED原字段`model_ddr_local`误命名为偏移，保留原文件及SHA，在RESULT明确纠正层级，实际RTL地址未改。SD预时钟80为仿真启动加速，不是板级上电时序；CPU/UI125，未实例化NPU计算。

## 首错保留

r1 CPU已完成CRC，但最终TB把每次scalar store补齐到256bit后的8个DMA stream word全计为有效写，错误要求合计128。r2改为按真实握手及WSTRB计数，同时严格要求128有效零word、128命令、1024含padding word，不改变Golden/CRC/DUT。实际加载BIN和Boot MEMH逐字节SHA相同；两个ELF容器SHA不同，均保留，不宣称ELF文件相同。r1原始FAIL、TB及输入清单完整保留，见MONITOR_CORRECTION。

## 交付边界

687段/72,378,368字节完整模型仅已有真实FatFs HOST逐地址重建及FreeRTOS BUILD资格，不能把本片段与旧SIM_ONLY Full74拼成整模型SD端到端PASS。现有512B真实SD→op0及动态原图/零图Full74为独立证据。下一步完整部署须运行正式FreeRTOS装载镜像，检验全部DATA/ZERO、DDR读回CRC和异常后禁止启动；权重常驻、多帧scratch/Camera所有权仍待真实两帧验证。

复现入口：`tools/run_c10_cpu_fatfs_slice.py`各stage加`--revision r2`，准确命令数组在各case/build/compile JSON。完成目录不可覆盖，重复验证需独立目录。外部保留ELF/BIN/Boot、ModelSim库和全部首错，不复制大数据库到Git。
