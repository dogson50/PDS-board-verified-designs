# C10 初赛 Git 与产物交接（2026-11-03）

> 并行分工记录，不是第二套工程进度账本；运行状态仍以 evidence/ACTIVE_PROGRESS.json 为准。

## 协作约束

- Codex 独占：experiments/vision_async/、experiments/vision_video/ 下的当前 RTL、仿真、Host、Firmware，及外部 A:/PDS-D750-p125-c10-integration-20261028 物理实现/板卡。
- ChatGPT 整理范围：当前仓库根目录明确过期的自动生成 PDS 临时文件、.gitignore 与本文件；不进入 Codex 当前候选，不改 RTL/固件、ACTIVE_PROGRESS 或实板结果。
- 发现原有追踪文件未提交、数十个未追踪源码/证据：**不能 git add .**。先让当前候选通过验证，再由 Codex 按来源白名单、证据 SHA 和必要时的发布清单选择性提交。
- 现有大体积 evidence/C10_RC2_NPU_TARGET_OSD_20261102 下的原始实板/摄像头数据为关键留存；任何清理必须排除该目录与 PDS 已通过物理数据库。
- main、CPU175、V1、origin 均不触碰，不进行 Push/Merge/Tag。

## 已确认的旧根目录临时输出

以下文件全部为 2026-11-02 19:51～20:00 的 root-level PDS 自动临时生成，**不是当前 Place**（当前实际进程使用 A:/PDS-D750-p125-c10-integration-20261028/.../demo_continuous_r1/soc_synth_r1/ 目录）：
- /command.log（0B）
- /stderr.log（0B）
- /stdout.log（0B）
- /dev_map.pds（约17KB）
- /synth.pds（约17KB）
- /impl.tcl（约0.8KB）
- /temp_projects/Main_Flow/（4个文件、约18KB）

仅清理上述明确匹配根目录的老临时产物；添加精确根路径 Git ignore 防止重现污染。保留所有有意义日志/证据。

## 提交交付建议（未经验证不能称 PASS）

1. **应用源码**：experiments/vision_async 当前候选 + experiments/vision_video 相关 Host/Firmware/测试，必须确认具体引用依赖，不能只提交最外层 run.py。
2. **工程配置**：约束/引脚、PDS 工程快照、精确 SHA、RAM 固件与受控 JTAG 工具，必须与同一候选相互匹配。
3. **评审材料**：架构数据流、CPU CoreMark 单独证据、SoC 资源/时序、Graph74 数值验证、真实视频/框 FPS 分解、场景演示视频。
4. **关键证据**：优先保留紧凑 RESULT/METRICS/uart 原件和视频/位流 SHA；大型逐帧 RGB/中间张量不直接全量提交 Git。
5. **冻结动作**：先检查 git diff --check、git status --short、白名单 staged diff --cached，再提交本地；未经用户明确范围的远端更新不自动 Push。

## 用户希望保持现场演示

长时间 demo 不应因15分钟检查点自动关闭；保持已授权的共享板排他、安全、原始证据与人工 STOP。Codex 当前负责实现，ChatGPT 不干预。
