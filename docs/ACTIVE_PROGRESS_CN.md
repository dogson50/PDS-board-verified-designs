# D750 v0.6 SoC 当前进度

更新：2026-10-23。当前仅收尾V1封存、上传和安全整理，不启动V2，不改变已验收设计。

## 已完成

- 用户现场确认HDMI实时画面、动态人脸框移动/离开/重入、连续稳定性和LCD/GT911触摸切页。原话“以上功能均正常”及独立上传授权均已记录。
- V1分支`feat/d750-soc125-host-yunet-v1`已正常上传，首次远端提交`32426aac6037e38ac19a07c424e97366e53a8581`；最后文档/清理提交以`git rev-parse HEAD`及远端同分支查询为准。
- 原integration本地bc651ee、远端200b9a2均为V1祖先，无其他工作树占用；两端冗余引用已删除，恢复命令见审计清单。main远端5f7975f、本地主工作树c89dfba未改；未Tag/Release或force push。
- 交接目录：`designs/v0.6.0-d750-175-camera-touch-integration/artifacts/soc125_field_accepted_20261023`，包含最终sbit/PNR ADF、loader/GUI、元数据和完整SHA256。
- 验收设计未改：CPU125/NPU50、NPU=1、Scratchpad4×128、Cache不变、R0诊断回传关闭。CPU实测125.010987MHz；Performance/Validation 5.390546746/5.360303618 CoreMark/MHz，Performance673.877571 CoreMark/s。Windows YuNet负责检测/画框；FPGA NPU独立INT8/GEMM/DMA/IRQ Golden。
- 演示按授权STOP退出，共22,662帧、约10.06FPS、1,128次NPU Golden、2,257次CPU心跳、698条触摸事件；锁释放，远端runtime保留。
- 交接验证通过526项源输入及全部二进制/GUI CRC。发现Git换行转换后，为冻结区添加`-text`，使Git对象字节精确符合现场SHA；531个Git blob检查PASS。只是存储/换行属性修正，磁盘RTL/固件/bit未变；忽略换行的源文件差异为零。
- A盘19个旧实验已压缩保留输入、日志、有效ADF并核验SHA后移除；1,085项未跟踪诊断已完整归档。11份旧PDS缓存、55个ModelSim/Python库目录、151个qpg文件已清理。本轮净释放40,459,979,809字节（约37.681GiB），精确SHA和路径见`V1_CLEANUP_SUMMARY.json`及清理JSON。通用空目录删除被自动审批拦截，未执行，空目录保留。
- 旧snapshot/rtl目录联接导致清理别名触及37份目标文件，已从原字节归档全部恢复并移除冗余联接。再次526输入校验PASS，无遗失源文件；修复证据和新增祖先联接防护均保留。

## 保留与待确认

保留V1当前完整物理工程、175MHz CPU工作树/物理基线、main、历史verified、verify/merge-tmp工作树和远端runtime。`d750-release`虽无独有提交但队友使用未知，`hdmi-only-release`有独有提交；两者暂留。A盘lab历史目录和pds_build*来源/依赖未确认，不猜测删除。详细清单见`docs/V1_ARCHIVE_AND_CLEANUP_CN.md`。

## 限制

本版不是175MHz整机或板载NPU人脸识别。SD字体/FAT通过，但完整图标/模型包和SYSTEM/VERSION.TXT缺失；4-bank不支持固定bank6/7自动卷积，完整YOLO、断电恢复和更长可靠性仍未验收。历史失败过程可由原Git提交及本地归档恢复，不把原始RESULT的PENDING回写成PASS。

## 交接与下一步

运行`host/run_v1_demo.ps1 -Mode Verify`（路径以本设计目录为前缀）。板卡已交还队友；恢复演示前协调使用共享锁，再显式BoardTest/Demo。操作见设计`docs/LIVE_DEMO_125_CN.md`。

本轮仅同步V1最后的交接/清理提交并核对远端SHA；最终核验记录保存在`A:\PDS-D750-local-archive-20261023\V1_FINAL_REMOTE_CHECK.json`，不为嵌入自身提交号反复制造文档提交。封存结束后停止，不进入V2；未来功能更新另行验证和授权。
