# 证据状态

当前状态以[候选README](../README.md)和[验证矩阵](../docs/verification.md)为准。

真实RTL仿真PASS、PDS构建成功、时序PASS、实板PASS是独立状态。r12完整构建和候选Bitstream已完成，资源足够，CPU200及全部已报告的Slow/Fast时序检查 **PASS**。外部IO预算与全部实板项目 **PENDING**；正式CoreMark性能INVALID；早期project/sim模型不作为真实链路证据。所有失败日志保留。

最终bit SHA256：`4b19f871c35c16441bc5ffaded6afb4028de71f528dd52b189aa1bf240bf8b58`。选择记录在 `build/selected_build.json`，全域/资源机器可读结果在 `build/r12_acceptance.json`，例外审计在 `build/r12_exception_audit.json`。未连接远端硬件，未创建verified tag或推送发布。
