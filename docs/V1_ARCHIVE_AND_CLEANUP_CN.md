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

## 当前进度

交接检查PASS：526项跟踪输入、bit/ADF/固件SHA、GUI CRC及传输依赖一致。新包装器默认只Verify，显式BoardTest/Demo才触碰板卡，复用原共享锁；本轮未重新占用队友板卡。

实际删除项、释放字节和最终远端校验在清理执行后追加；此处为先行白名单，不是已完成声明。上一阶段已清理14个ModelSim库230,202,066字节，原清单保留，不与本轮重复计算。
