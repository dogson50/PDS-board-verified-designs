# D750 当前生效规则

开始或恢复工作先读 `docs/ACTIVE_GOAL_CN.md`、`docs/SOC_FIRST_BRINGUP_POLICY_CN.md`、`docs/ACTIVE_PROGRESS_CN.md`、`evidence/ACTIVE_PROGRESS.json` 和设计内发布门禁。

## 当前任务：V1 独立封存与审计清理

- 工作树 `A:\PDS-D750-175-camera-touch`，分支 `feat/d750-soc125-host-yunet-v1`；不复制工程、不创建空 V2 分支。
- 用户已现场确认视频、人脸动态框、触摸及连续稳定性，并授权仅 V1 正常 Push。允许审计后清理完全覆盖、无独有成果、无队友依赖的旧分支和可重建临时文件；不得因旧的“等待上传授权”记录重复索要批准。
- 冻结 CPU125/NPU50、NPU=1、Scratchpad4×128、Cache 未削减、R0 诊断回传关闭的验收版。只整理文档、交接工具与证据，不修改已验收 RTL/PLL/FDC/固件/bitstream，不运行性能实验或 V2 开发。
- 人脸检测运行在 Windows YuNet，FPGA NPU 独立真实计算。不能宣传为板载 NPU 人脸识别。
- 远端演示已按用户授权停止，锁已释放；保留远端 runtime，不重新占用队友板卡，不写 Flash/SD。
- 禁止 main 合并/修改/重置、Tag/Release、force push、`git reset --hard`、`git clean -fdx`、未经审计的批量递归删除。
- 保护原 175 MHz 物理工程、`A:\PDS-D750-CPU-work`、历史 verified、队友项目及 `A:\PDS-D750-verify`、`A:\PDS-D750-merge-tmp`。无法确认独有价值或使用人的分支/目录保留并列明。
- 删除前检查 Git 跟踪、提交可达性、工作树占用、文件依赖和活动进程。仅白名单清理；必要输入/失败原因/关键日志先归档并校验 SHA256。
- 中文 README 与记录，Conventional Commits。本轮授权不覆盖未来功能更新；影响功能的变化必须重新验证并获得批准。

历史性能恢复策略见 `docs/CPU_FIRST_NPU_AREA_POLICY_CN.md`，不属于本轮执行范围。
