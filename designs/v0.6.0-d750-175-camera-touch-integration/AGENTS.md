# D750 175 MHz 摄像头/触摸整合候选规则

**2026-10-23 当前规则覆盖下文历史阶段描述**：用户已现场验收，授权仅 `feat/d750-soc125-host-yunet-v1` 正常 Push 及审计通过的安全清理。冻结 CPU125/NPU50、NPU=1 验收设计；不修改 RTL/PLL/FDC/固件/bit，不启动 V2，不合并 main、不 Tag/Release。演示已安全停止释放锁，保留远端 runtime。原 integration 完全覆盖后可按最新授权删除，其他队友/独有成果保留。根 `AGENTS.md` 与 `docs/ACTIVE_GOAL_CN.md` 为本轮准则，不重复索要已给出的上传批准。

- 只在本目录开发；`main`、历史 verified 目录、v0.5 和队友 CPU 分支保持冻结。
- D750 175 MHz CPU-only、D750 LCD/GT911 和 B044 视频的证据分开记录；新整合版必须重新验证。
- **2026-10-22 最新用户目标（覆盖此前 CPU 必须先 175 MHz 的旧要求）**：先做出可在真实 FPGA 上运行的完整 v0.6 SoC，必须 `ENABLE_NPU=1`，保留 CPU/DDR/摄像头 HDMI/触摸真实功能。允许阶段一合法降低 CPU/NPU 频率和 NPU 吞吐、并行度，允许可回退且功能验证过的 CPU Cache 临时资源配置；不以独立 CPU 175 MHz、CoreMark/MHz≈5.35 阻碍整机首次上板。先把 DRM/LUTRAM/LUT 资源压到容量内；175 MHz/5.35 性能在第二阶段恢复和重新测。
- 每次继续任务先读仓库根目录 `docs/ACTIVE_GOAL_CN.md`、`docs/SOC_FIRST_BRINGUP_POLICY_CN.md`、`docs/CPU_FIRST_NPU_AREA_POLICY_CN.md`（第二阶段恢复目标）、`docs/ACTIVE_PROGRESS_CN.md` 与 `evidence/ACTIVE_PROGRESS.json`；原 175 MHz 独立 CPU 结果只能作性能基线，当前完整 SoC 必须重新测时序和 CoreMark。
- **原 175 MHz PDS/ADF 布局布线、PLL、FDC、有效时序约束和 CPU 关键 BRAM/FF 位置必须优先审计并尽可能复用**。只在原物理工程副本上尝试合法增量实现或位置继承；不支持时记录工具证据，再复用合法约束与成功的综合/P&R 参数。完整 v0.6 必须重新完成多角 STA 和实板验收；详见根目录 `docs/ACTIVE_GOAL_CN.md`、`docs/CPU_FIRST_NPU_AREA_POLICY_CN.md`。
- **当前先修真实 STA 再上板**：此前 DRM 414.5/415 为旧失败基线；最新 NPU=1、CPU150/NPU50、4×128、R0off 候选综合已合法（DRM 360.5/415），不继续无目标压缩 NPU/Cache。2026-10-22 22:02 的最新完整 P&R 最差 Setup -1.846ns（DDR PHY→CPU）、Hold -1.394ns（CPU→DDR PHY）、CPU 同域 Setup -0.817ns，且有 SCF 无有效起点、未约束 IO 警告；必须从最新原始报告核实跨域性质、约束有效性、真实 CPU/DDR/RGMII 时序，禁止虚假 false path/multicycle。每轮修一个最大真实瓶颈，尽快取得合法多角 STA、完整初始化、匹配 bitstream 和实板 Boot/DDR/NPU/视频验证。Scratchpad 暂保留 4×128，记录固定 bank6/7 自动卷积不支持的兼容性缺口；4×256、8×128 A/B 不得阻碍首次整机上板。保持真实 NPU Golden 和摄像头→HDMI，不允许 NPU 空壳或假 PASS。
- 主机端默认使用远端 Windows USB 摄像头 index 0、`169.254.82.148 -> 169.254.82.2:5000`；不要在 Rubber 上伪造板卡实测。
- PDS 流程串行运行并使用已有共享锁；不删除其他工作树、不写 Flash/SD。
- 重要提交使用 Conventional Commits，README 和实验记录使用中文。
- 现场功能确认与上传批准分开记录；只有功能PASS和用户明确“可以上传”同时具备才可发布。当前已验收产物保持冻结，未经单独批准不Push/main合并/Tag/Release/删分支，分支清理还需发布后另行审计确认。
