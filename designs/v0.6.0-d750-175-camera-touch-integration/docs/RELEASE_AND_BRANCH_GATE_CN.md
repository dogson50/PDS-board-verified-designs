# v0.6 发布与分支管理门禁

**2026-10-23最新授权覆盖下文历史门禁**：用户已现场确认，并另行授权仅`feat/d750-soc125-host-yunet-v1`正常Push、及经过审计的无用分支/重复临时项目清理。原integration完全被V1覆盖后可删除；其他独有成果、队友依赖不明分支与受保护基线保留。禁止main合并/修改、Tag/Release、force push和V2开发。演示已按授权停止释放板卡锁，保留runtime。验收RTL/PLL/FDC/固件/bit不改。完整范围见根`docs/ACTIVE_GOAL_CN.md`，下文为现场验收前的历史规则，不再作为等待重复授权的依据。

## 现场验收前

- 只在 `feat/d750-175-camera-touch-integration` 本地开发和提交。
- 允许本地 RTL、固件、仿真、PDS 和共享板卡易失 JTAG 测试。
- 禁止 GitHub push、合并 `main`、创建 Tag/Release，以及删除任何本地或远端分支。
- 不得用独立 175 MHz CPU、NPU=0、NPU=1/125 MHz 或历史视频工程结果冒充 v0.6 整机验收。
- 不得清理 `main`、历史 verified、175 MHz 物理基线、`A:\PDS-D750-verify` 或 `A:\PDS-D750-merge-tmp`。

## 最终发布顺序

1. 完成同一份 RTL、PLL、FDC、PDS 数据库和 bitstream 的整机验证。
2. 在共享板卡完成 CPU、DDR、NPU、视频、HDMI、LCD/GT911 和并发稳定性测试。
3. 准备真实 USB 摄像头、Windows YuNet、B044 Ethernet 和物理 HDMI 演示。
4. 通知用户现场验收，并等待用户明确回复：`我确认 v0.6 实板人脸画框效果没问题，可以上传。`
5. 核对验收现场使用的 RTL、PLL、FDC、固件、bitstream SHA256 与待发布提交完全一致。
6. 用户确认后才允许推送当前整合分支；仍需另行获得分支清理确认。
7. 推送后先生成分支审计清单：每条分支的未合并提交、唯一历史成果、是否已由 `main` 保留、删除风险和建议动作。
8. 用户确认清单后，才删除已被正式版本覆盖且不再需要维护的本地/远端分支；保留必要历史版本和可追溯证据。

2026-10-23用户已回复现场视频/动态人脸框/触摸检查“以上功能均正常”。该问题明确不授权上传，因此只记录功能PASS，发布门禁保持关闭；不再次要求用户重复同样功能检查。下一步等待用户另行明确“可以上传”。

任何验收后影响功能的 RTL、PLL、FDC、固件、脚本或 bitstream 变化，都会使原确认失效，必须重新验收。当前状态以仓库根目录`evidence/ACTIVE_PROGRESS.json`的`github_push_allowed=false`及本设计`evidence/soc125_hdmi180_20261023/USER_FIELD_CHECK_20261023.json`的用户原话为准。构建及自动化RESULT保留当时的状态，不回写历史证据。
