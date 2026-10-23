# 验证报告

本版本已完成 PDS 生成、时序检查、远程 JTAG 下载、CPU UART 下载和台式机 HDMI 摄像头源检查。PDS 日志出现 `The done bit is 1`，本地 bit 与远端上传 bit 的 SHA256 均为 `1828dc13f681ba76a2d454768bffa1829e6c30c7ee4fbde9288519ef4e279ca6`。

时序报告为 `Design Summary : All Constraints Met.`，摘要在 `evidence/TIMING_CHECK.json`，原始 `.rtr` 文本以 `evidence/TIMING.rtr.zip` 保存。摄像头源检查观察到 1280x720、74.25 MHz、约 30 fps，窗口位于 FPGA secondary 并持续产生帧。用户随后确认物理 HDMI 屏幕显示摄像头图像，因此本版本记录 `functional_acceptance=true`；`production_release_accepted` 仍保持 false，等待项目维护者审核并打 tag。

完整原始证据位于 `evidence/`，不要只保留摘要 JSON 而删除下载日志或 UART 原始记录。

