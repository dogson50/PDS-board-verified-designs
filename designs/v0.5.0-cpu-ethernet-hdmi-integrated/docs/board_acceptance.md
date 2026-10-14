# 后续实板验收入口

本轮CPU/UART/SD/DDR/Cache/L2及CoreMark实板检查已通过，见[实板结果](board_results.md)。视频连接、摄像头、物理HDMI、实际FPS和CPU＋视频实板压力仍为 **PENDING**，完整验收前不得标记verified。

## 使用本轮产物

先核对 `evidence/build/selected_build.json`、`candidate_bitstream.sha256`、`r12_INPUTS_SHA256.json` 和最终时序结论。`c09_b044_integrated_candidate.sbit` 是待测候选，父版本的旧bit与实测成绩不能作为该候选证据。顶层NPU关闭，CPU保持200 MHz；UART默认921600 baud，实际COM口现场确认。

本机已知共享板卡流程在 `A:/soc200_performance_r17_work/c09_experiments_r1/remote/BOARD_RUN_PLAN.md`。远端 `xj_desktop@xiaojun.tail1d9244.ts.net`，SSH ED25519指纹应为 `SHA256:HS8zlVxhHfj0Dxc1RXeMoMeBmlRExBH+4fUwSfs1Ngk`。已有锁位置为 `E:/PDS_CPU/handoff_20261009/work/soc200_scratch/volatile_board_access.lock`；执行时必须重新检查锁、编程进程、UART占用及存储预算，不能假定现在空闲。

仅在无人占用且取得共享锁后下载易失FPGA配置；配置服务为远端 `127.0.0.1:65420`。记录bit哈希、编程返回码、Done与实际UART响应。不写Flash、不覆盖或格式化SD。释放自己取得的锁并保留现场日志，不移除他人的锁。

## 顺序与证据

| 阶段 | 检查内容 | 当前状态 |
|---|---|---|
| 基础运行 | JTAG、CPU Boot、UART Loader、SD只读启动、DDR应用、Cache/L2维护 | PASS；三次易失下载与五项应用检查 |
| 无摄像头视频 | 使用B044发送协议产生1280×720 RGB565测试帧；逐帧比对回传像素、丢帧与错误计数 | PENDING |
| CPU性能 | 同C09合规CoreMark长测，Boot/private DDR性能与校验种子 | PASS；四次约24秒，各10000迭代 |
| 摄像头与显示 | 30秒/60秒传输、物理HDMI画面、有效FPS与完整帧像素差异 | PENDING |
| 联合压力与恢复 | CPU/Cache/DDR负载＋连续视频＋SD，多次复位/重建链，记录双方性能退化 | PENDING |

视频工具复用 [B044 tools](../../v0.2.0-r0-ethernet-camera-720p/tools)，先核对新的UART协议与参数。物理HDMI必须有实际观察/采集证据；程序初始化成功不能替代画面验收。CoreMark对照C09 Boot 2.07677 / DDR 2.07257 CoreMark/MHz，视频对照B044约29 FPS，但新系统结果必须重新测量。

每次实验独立保存JSON结果、原始日志、输入/bit哈希和PASS/FAIL/PENDING。完整实板验收及P&R时序均通过后，才进入正式tag/GitHub发布流程。

## 复现本轮CPU检查

在远端新建独立暂存目录，放入候选bit并命名为`candidate.sbit`，复制`selected_build.json`和tools下三个`run_board_*.py`脚本，再复制`evidence/board/coremark_inputs`及`cache_firmware`子目录。先用`remote_board_preflight.ps1`核对锁、下载器与串口。SSH显式使用已核验的known_hosts文件，保持StrictHostKeyChecking和ED25519指纹校验。

依次运行`py -3 run_board_smoke.py`、`py -3 run_board_coremark.py`、`py -3 run_board_cache.py`。每个脚本自行非阻塞取得同一共享字节锁、独占当前识别到的CP210x串口、重新下载已核对SHA256的r12，再保存独立日志并释放锁。输出目录已存在时拒绝覆盖；复测必须使用新的暂存目录。脚本不写Flash/SD，结束时恢复Boot与SD自动APP。
