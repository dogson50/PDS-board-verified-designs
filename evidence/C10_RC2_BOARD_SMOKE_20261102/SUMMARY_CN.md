# V1健康检查与RC2首次实板冒烟（2026-11-02）

**结论：首次受控上板成功。** 用户现场上电后按原计划执行V1；V1通过后取得独立RC2授权，两个阶段均真实退出0。不是仿真，也没有将V1成绩移给RC2。

| 项目 | V1冻结健康检查 | RC2 HDMI修复位流 |
| --- | --- | --- |
| 位流SHA前缀 | `b4a55ebb` | `fae3063e` |
| JTAG / 配置 | 唯一PG2L200H，易失SRAM，DONE=1 | 唯一PG2L200H，易失SRAM，DONE=1 |
| 原Boot / UART | COM7 921600，16193B原loader | 原Boot下载839B程序至0x2000，UART完整61B |
| DDR | cached/uncached各128KiB、两种模式PASS | 0x90020000两种4KiB写入/读回，CRC `48715463` PASS |
| CPU / NPU | CPU实测125.011280MHz；原NPU微测试PASS | CPU真实执行DDR诊断；Graph74未板测 |
| 用时 | 84.062秒 | 35.329秒 |

RC2真实UART：

```text
RC2_SMOKE_BEGIN
RC2_SMOKE_PASS bytes=00001000 crc=48715463
```

全程持原真实首字节排他锁；结束后服务/COM7关闭，后探针锁FREE且文件未改。远端原GUI不动，板卡保留成功RC2诊断态；未回滚、未写Flash/SD、未改跳线。完整V1回滚文件仍在独立交付包，只有明确恢复授权后执行。

用户确认HDMI已接线，**显示器720p60锁定、像素和画框未确认**；839B程序无视频帧源。SD全模型装载、Graph74、Camera/连续帧和真实检测画框仍无RC2实板资格，独立DRC/完整外部IO亦未升级。V1本轮未运行CoreMark。凌晨空链失败原件保留，上电后扫描成功不等于已独立测明早前故障原因。

32份板卡原始文件逐份对远端SHA；连同6次传输及控制脚本共56份原件归档于`raw/`，索引[RAW_INDEX.json](RAW_INDEX.json)，结论[RESULT.json](RESULT.json)。远端分别保留在`C:/Users/xj_desktop/v1_health_20261102_morning_r1`、`rc2_smoke_20261102_morning_r1`。位流/输入同源链见原离线包，无新综合/Place/Route/长仿真或清理。

下一项唯一高价值任务：**RC2生产视频/HDMI的受控实板验证**，先取得真实信号锁定/完整帧扫描证据，再进入SD模型和NPU工作负载；不重复V1或盲目重跑P&R。
