# V1 封存与保留/删除清单

更新：2026-10-23。执行范围为用户授权的V1独立分支上传、安全分支清理与可重建缓存整理；不合并main，不Tag/Release，不force push，不启动V2。

## 正式保留

- `main`：远端`5f7975fd9ab700bcb52627cb231813386a6dfd10`；本地主工作树另有历史提交，不修改两者。
- `feat/d750-soc125-host-yunet-v1`：从验收提交`bc651eec2a025d032d32694437caea03b991dbbf`建立，沿用现有工作树，不复制工程。最终提交以远端分支查询为准。
- 原175MHz：`feat/d750-l2-fmax`/`09940a06b369b19b4dd9daefbb8b5f2a650d4f02`、CPU工作树、原PDS实验及验证归档均保护。
- V1完整物理候选`A:\PDS-D750-soc125-hdmi180-20261022-b4d128`；Git仅保存一份最终PNR ADF与bit/固件/精简证据，不上传重复PDS缓存。
- 历史verified、v0.5共享锁/固件打包工具、v0.2 B044发送器仍为依赖，不删除。
- 远端Windows演示runtime保留，演示已停止、COM7及共享锁释放。终态见设计证据`DEMO_STOP_HANDOVER.json`。

## 分支审计与动作

| 分支 | 审计结论 | 动作 |
| --- | --- | --- |
| 原 `feat/d750-175-camera-touch-integration` | 本地bc651ee、远端200b9a2均被V1完整覆盖；本任务旧分支，无其他工作树占用 | V1 Push及远端校验成功后删除两端引用；提交从V1可恢复 |
| `feat/d750-l2-fmax` | 175MHz基线，CPU工作树正在使用 | 保留 |
| `d750-release` | 相对origin/main无独有提交，但无法确认队友是否仍使用 | 暂留，需队友确认后才能删除 |
| `hdmi-only-release` | 独有提交4069482，独立HDMI方案，不能证明已完整替代 | 保留，需负责人确认归档与依赖 |

原integration恢复命令：`git branch feat/d750-175-camera-touch-integration bc651eec2a025d032d32694437caea03b991dbbf`。无需为恢复保留冗余长期分支，也不创建Tag。

## 本地整理计划

1. 检查没有PDS/ModelSim进程写入，核对Git跟踪及当前526项输入。
2. 对19个明确属于本轮旧scratch/soc150/soc125-accfix实验的目录，压缩保留全部非生成输入、脚本、日志、时序报告和有效布线ADF；重建性中间网表/ModelSim库单列删除。原175MHz和V1当前物理工程不在白名单。
3. 对仓库未跟踪的旧诊断脚本、失败日志和重复候选先完整本地归档校验，再从正式工作树移出；新增交接源码/证据先提交，不能误归档删除。
4. 精确删除带ModelSim库标识、无跟踪文件、无链接、无活动进程的`work`目录和Python缓存，保留父目录源码/报告。
5. 本地归档统一在`A:\PDS-D750-local-archive-20261023`，每包SHA256及恢复入口写入清理JSON；不将大型旧工程重复上传Git。

旧`A:\PDS-D750-lab-20261019/20/21`、`A:\pds_build*`、verify/merge-tmp工作树涉及保护或队友依赖，本轮不猜测删除。主工作树main也不清理。GitHub不会只剩两条分支：受保护/独有/队友使用不明分支必须先保留。

## 最终执行结果

- V1首次成功上传提交`32426aac6037e38ac19a07c424e97366e53a8581`；最后清理记录提交以远端V1分支为准。旧integration两端引用已删除，main未变；无Tag/Release/force push。
- A盘19个旧scratch/soc150/soc125-accfix实验目录已完成ZIP归档、逐文件SHA验证并从根目录移除。当前V1物理工程、175MHz物理工程、历史lab和队友项目保留。
- 仓库内11份旧PDS缓存已移除，关键报告/布线检查点先行压缩保留；55个ModelSim/Python库目录、151个遗留qpg文件已清理。
- 1,085项未跟踪诊断/重复文件已本地完整归档。原snapshot/rtl目录联接导致别名清理触及37份跟踪源码，已从归档恢复原字节，删除冗余联接，并新增祖先联接防护。526项输入重检PASS，无源码遗失；净释放量已扣回恢复文件字节。
- 本轮净释放文件空间 **40,459,979,809字节，约40.46GB / 37.681GiB**。按删除字节减ZIP/清单及恢复文件统计，不含文件系统分配差异和Git对象增长。上一阶段230,202,066字节单列，不重复计算。
- 所有归档位于`A:\PDS-D750-local-archive-20261023`；ZIP约792MB，每包SHA和逐文件清单见设计证据`Projects.cleanup.json`、`PdsCaches.cleanup.json`及`Untracked.cleanup.json`。缓存清单、保护175MHz文件哈希和总统计见`V1_CLEANUP_SUMMARY.json`。
- 通用空目录扫描删除被自动审批拦截，未执行；允许空目录保留。没有用批量强制清理补做。

源码存储审计发现222项验收输入原Git对象被换行归一化；冻结区现设置`-text`并按现场磁盘原字节保存。531个Git对象SHA校验PASS；忽略行尾的RTL/软件差异为零，bit/ADF/固件SHA不变。详见`V1_GIT_OBJECT_CHECK.json`。

## 远端与本地保留

GitHub最终保留5条：`main`、`feat/d750-soc125-host-yunet-v1`、`feat/d750-l2-fmax`、`d750-release`、`hdmi-only-release`。后两条不能确认队友依赖/独有成果已被替代，暂不删除。

本地保留5个工作树：主仓库main、当前V1工作树、CPU优化工作树、受保护的verify和merge-tmp。未重复创建工程或工作树。核心物理工程只有当前V1与原175MHz作为本轮入口；lab历史和pds_build*暂留待负责人判断。

## 恢复归档

先按清理JSON核对ZIP的SHA256，再解压到**新的空目录**，不要覆盖成功工程。例如`Expand-Archive -LiteralPath A:/PDS-D750-local-archive-20261023/PDS-D750-soc150-accfix-20261022-b4d128.zip -DestinationPath A:/restore-soc150-review`。包内保留相对路径；删除的中间网表/仿真库按`.files.json`的`omitted_rebuildable`清单重建。仓库未跟踪诊断包`repository-untracked.zip`也只解压到新目录，**不要恢复已删除的snapshot/rtl联接**。正式运行只用V1交接目录和板测脚本，不用历史失败候选。

详细失败分析和旧进度可从验收提交bc651ee及本地归档读取；不需要在首页重复列出全部实验。

## 交接检查

交接检查PASS：526项跟踪输入、bit/ADF/固件SHA、GUI CRC及传输依赖一致。新包装器默认只Verify，显式BoardTest/Demo才触碰板卡，复用原共享锁；本轮未重新占用队友板卡。

全部清理报告对应真实执行结果；原始现场、UART和STA记录不回写。验收设计保持冻结，板卡已交还队友，不启动V2。
