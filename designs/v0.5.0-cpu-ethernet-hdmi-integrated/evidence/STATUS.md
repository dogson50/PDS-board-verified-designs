# 证据状态

当前状态以[候选README](../README.md)和[验证矩阵](../docs/verification.md)为准。

真实RTL仿真PASS、PDS构建成功、时序PASS、实板PASS是独立状态。r9完整构建和候选Bitstream已完成，资源足够，**时序FAIL**。缺少硬件的项目全部PENDING；正式CoreMark性能INVALID；早期project/sim模型不作为真实链路证据。所有失败日志保留。

最终bit SHA256：`d0d65025ba96f22220d829e21a94868d37ace3f14beecb6729a560a7297cd892`。选择记录在 `build/selected_build.json`，全域/资源机器可读结果在 `build/r9_acceptance.json`。未连接远端硬件，未创建verified tag或推送发布。
