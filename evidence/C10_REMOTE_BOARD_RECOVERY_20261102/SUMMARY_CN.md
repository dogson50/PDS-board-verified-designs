# 远端已恢复，可申请V1健康检查窗口

2026-11-02，尚未占板。当前SSH、锁和进程均实际刷新，未以历史失败或锁文件存在作判断。

- **SSH PASS**：显式`id_ed25519_a800`公钥认证、host key匹配，退出0，远端`Xiaojun/xiaojun\xj_desktop`。每条查询25秒上限，stdout/stderr/退出码及SHA独立保留。
- **首字节锁空闲**：两次`msvcrt.LK_NBLCK`取得后立即释放；1B文件未写入/删除，size/mtime不变。最终无`cdt_cfg_shell/cdt_js/openocd`、65420无监听。PDS GUI51668/90092、MCP90928/69184和Quartus后台jtagserver38700保留。队友`read_banks8`为离线模块综合，最终Python/PDS子进程已结束；未发现活动占板者。探针不保留租约，实际操作仍须重新持锁。
- **V1资产可复用**：远端qualified-r1位流`b4a55ebb...`、loader`007e65e8...`与本地10/23验收匹配。CPU125/NPU50，不是独立CPU175。qualified目录的runner SHA`605e1203...`与本地逐字节一致，包含下载后复扫/DONE检查；远端designs/host目录的旧runner`15505d8d...`不能误用。依赖及pyserial3.5存在。
- **成功经验已核实**：10/23 r6扫描/复扫原日志有USB Cable II、PG2L200H、DONE=1；UART有cached/uncached两模式128KiB DDR PASS。r11及live UART有双模式CoreMark11000次、valid=1、5.39055/5.36030 CoreMark/MHz；现场视频/触摸已验收。不能迁移为当前C10实板/人脸网络成绩。
- **RC2仍无位流**：533输入、321保护项、13物理产物重新核SHA通过；优化ADF`1af6bf51...`不变。55603 LUT/48335 FF/241.5 DRM/156 APM，Route96337/96337，27HDMI端点Slow/Fast四组PASS保持。2011/2018/2009共13条Map诊断与已验收V1相同（只归一化FDC路径）；完成继承归因，不冒称独立DRC PASS。剩余离线工作是工具最终合法性/位流阶段诊断处置及同源SRAM位流生成/哈希，不需要再综合/Place/Route。

**唯一现场请求**：批准一次不超过10分钟的V1易失JTAG/UART/DDR维护窗口，肖俊确认同一已验收板、供电/跳线/附件安全且未变、当前使用者同意释放。窗口允许覆盖当前易失配置并保留约定V1诊断态；如必须恢复队友原镜像，先指定现存回滚文件/SHA。不是索取整套PCB资料，也不授权RC2、Flash/SD写入或改跳线。

待授权命令见[HEALTH_CHECK_CN.md](HEALTH_CHECK_CN.md)。Ethernet/face模型/完整外部PCB签核不阻塞冻结V1健康检查。JTAG链、FPGA当前供电和真实UART只能在获准窗口确认，USB枚举不能替代。

机器索引与SHA见[RESULT.json](RESULT.json)。原始查询在外部`vision_video_r1/remote_recovery_20261102`。一次内联PowerShell变量展开导致的ParserError独立保留：SSH认证成功，文件内静态查询r2随后通过。RC1/原RC2/修复RC2/V1/CPU175原件未改，无新PDS/仿真、UART/JTAG操作或清理。
