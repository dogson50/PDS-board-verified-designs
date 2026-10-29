# CPU→SD→DDR：512B真实软件闭环

结论：CPU指令、生产SD驱动、原生SD控制器、共享DMA及DDR模型联合验证通过；不是板载SD或完整模型装载验收。

| 项目 | 实测 |
| --- | --- |
| Payload | FEATURE原始输入片段512B，SHA256 `dc15994394374ed3e90d250afd6cc3d8f228c5ed9a7d03e94f28bc197e85c1fc` |
| 地址 | raw LBA `0x123` → CPU uncached `0x90400000` → DDR-local `0x10400000`，C10 feature offset `0x00400000` |
| 正常 | 5307908 CPU周期；13条SD命令/1sector；AW/B各1，CPU读回AR512；CRC `4811590c`；marker `600d5100` |
| 写响应故障 | 注入BRESP错误，生产软件返回失败；marker `bad00005`，无无条件PASS |
| 数据破坏 | DDR第17字节翻转，CPU计算CRC `c58d69ef`，marker `bad00006` |
| 严格退出重跑 | 正常123.500s、BRESP115.954s、破坏117.141s；各有匹配完成文件且无fatal |
| 退出门禁 | 正常exit0；fatal（含PASS字样）、缺完成标记、测试超时均exit1，见`exit_gate/RESULT.json` |

首个阻塞根因是测试平台使用r17专用应用入口CPU，而本测试固件链接在Boot `0x2000`。现绑定正确INIT整机综合清单中的原始CPU/互连/外设源码并逐文件核对SHA。32bit软件标记在真实CSR写握手捕获，不从8bit LED输出反推。未吞掉Trap、MMIO或SD状态。

板级SD上电预时钟64000在本短测试中仅用层次参数改为80；该模型加速沿用已验证的SD引脚测试，不具备板级上电时序资格。正式RTL不改。即使加速，真实命令初始化仍需约524万CPU周期；保留600万周期明确超时，不缩减正常SD事务。CPU目的地址不在缓存窗口，fence只用于排序，不声称它清理Cache。

复现（Windows PDS工程不移动，WSL仅交叉编译）：

```powershell
py -3 tools/run_c10_sd_cpu.py --prepare --run
py -3 tools/test_modelsim_exit_gate.py
```

`--prepare`拒绝覆盖已有实验。当前目录为`A:/PDS-D750-p125-c10-integration-20261028/experiments/sd_cpu_payload_r1`；保留该目录时可用`--refresh-fixture --run`归档旧日志后复现，但同源结果无需重复执行。`RESULT.json`含全部RTL/固件输入SHA、命令及结果；ELF/bin/Boot镜像、卡模型和关键日志在本目录。首轮平台故障及旧退出门禁原型保留于外部`diagnostics`，不作为生产RTL失败。

尚未验证：FreeRTOS任务调用本装载器、FatFs簇边界/完整资源文件、物理SD/DDR PHY、SD数据交付真实C10算子、实板。r17 Full74仍为SIM_ONLY独立证据。
