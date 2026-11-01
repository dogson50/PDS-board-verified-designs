# RC2离线首测交付（2026-11-02）

**结论：独立SRAM位流、完整测试包及离线预检已完成，等待现场一次安全确认。** 今晚不再SSH/JTAG/UART，不重综合/Place/Route。此前`JtagServer-0306`失败日志原件保留；无新板卡操作，无需回滚。

RC2 HDMI修复版从冻结优化ADF `1af6bf51138c90e1e2f6048644cb2f73bc2da4e9038fda48752ca02ad319f811`直接生成，PDS退出0、67.64秒，仅Generate Bitstream。9,188,552B位流SHA256：

```text
fae3063ecb407b2506f81bfc4a14d926e47ea81f7bf50267abf94125822c2b3d
```

CPU125/NPU50/NPU=1、533项输入、321保护项、153管脚和实际Boot INIT身份核对通过；冻结候选787文件未变。保持55603LUT/48335FF/241.5DRM/156APM/5501LUTRAM、Route96337/96337及HDMI27端点Slow/Fast Setup/Hold四组覆盖。13条Map诊断与验收V1一致并逐项处置；生成日志无Error/Critical。独立DRC没有可核实公共入口，仍**未证明**；外部IO及板测资格不升级。help不支持命令的原始错误另存，未隐藏或用于生成。

交付目录：`A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1/rc2_offline_delivery_20261102/first_board_package`。同级ZIP `c10_rc2_first_board_20261102.zip`的SHA256为`605ca33bb9266697413e219d2258693172e22f91afce1c044a06f5edff55fedd`；未上传远端。包内含冻结V1/原qualified runner/loader、新RC2、839B首测固件及源码、预期UART/CRC、完整SHA与日志/回滚步骤。

包内默认入口纯离线，不触及硬件：

```powershell
py -3 -B board_handoff.py precheck --pds-bin A:/pango/PDS_2025.2-ads/bin
```

全包/ZIP哈希、CRC、Python语法、工具路径及7项安全测试PASS。明早命令见[RUNBOOK_CN.md](RUNBOOK_CN.md)，一页现场项目见[ONSITE_CHECKLIST_CN.md](ONSITE_CHECKLIST_CN.md)。V1必须唯一PG2L200H、DONE=1、UART及128KiB cached/uncached DDR/CRC通过；失败立即停止，不自动重试/回滚。V1通过后**单独请求RC2编程授权**；RC2首测只验证原Boot下载839B程序、真实CPU两种4KiB uncached DDR及`RC2_SMOKE_PASS bytes=00001000 crc=48715463`。HDMI现场锁定单独记录，不冒充画框、SD、Graph74或face模型实板PASS；Ethernet排除，TX常0、网线断开。

唯一现场节点：**确认同一已验收板已安全上电，指示、JTAG方向及参考连接、J20/J24/附件状态安全且板卡已释放，可执行已授权V1健康检查。** 独立证据索引为[RESULT.json](RESULT.json)，逐项工具日志在`raw/`。V1/RC1/原RC2/修复RC2与CPU175保护；不Push/Merge/Tag、不清理冻结资产。
