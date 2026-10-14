# 证据状态

当前状态以[候选README](../README.md)和[验证矩阵](../docs/verification.md)为准。

真实RTL仿真PASS、PDS构建成功、时序PASS、实板PASS是独立状态。r12完整构建已完成，CPU200及全部已报告的Slow/Fast时序检查 **PASS**。CPU/UART/SD/DDR/Cache/L2实板检查、四次CoreMark长测 **PASS**，Boot 2.07677 / DDR 2.07258 CoreMark/MHz。外部IO预算、摄像头/HDMI/FPS/视频实板压力 **PENDING**；整体为CANDIDATE_UNVERIFIED。一次迭代ModelSim性能仍INVALID，早期project/sim模型不作为真实链路证据，失败日志保留。

最终bit SHA256：`4b19f871c35c16441bc5ffaded6afb4028de71f528dd52b189aa1bf240bf8b58`。选择记录在 `build/selected_build.json`，时序/资源结果在 `build/r12_acceptance.json`，例外审计在 `build/r12_exception_audit.json`，实板记录在 `board/`。三轮板卡操作均已释放共享锁，最后恢复Boot/SD自动APP。候选工程和证据已推送GitHub main；未创建verified tag或Release。
