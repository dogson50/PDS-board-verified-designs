# 运行与恢复指南

## 当前服务：只观察，不另启动

现场主机：`xj_desktop@xiaojun.tail1d9244.ts.net`。现有手动任务：`CodexD750_c10_async_demo_continuous_20261103_r1`。服务目录：`C:/Users/xj_desktop/c10_async_demo_continuous_20261103_r1`。2026-11-03 19:23只读心跳仍有真实完成记录；每次引用“当前运行”应注明观察时刻。

读取 `LIVE_SERVICE.json`、`board_result/METRICS.json`、`runner.stdout` 可观察运行；不要打开第二个串口或JTAG客户端。`RUNNING`及更新的时间戳、inferences/OSD generation、clean commit、scan/update计数须共同看，不能只看任务名或锁文件存在。

原runner PID5180在 `with guard.exclusive()` 内调用until-stop流；该上下文覆盖整个流，退出才释放真实锁。共享锁路径：`E:/PDS_CPU/handoff_20261009/work/soc200_scratch/volatile_board_access.lock`。检查不获取第二份锁、不删除锁文件、不干预其他任务；OS进程证据及原代码的锁覆盖范围一起留存。

## 人工停止

只有用户明确要求停止，才在服务目录创建 `board_result/STOP`。已有runner负责停止自己的sender/camera、关闭UART/config服务、保存原始RESULT并释放锁。等待正常退出；不自动删除STOP后重启。fatal时服务进入FAULT_HOLD，停止新的输入/推理并保留最后clean帧和遥测，等人工STOP，不自动重烧。

## 需要恢复时

当前正在运行时不要执行本节。先阅读原始RESULT、stderr、首错UART以及Windows启动时间，区分正常STOP、fatal和主机重启。不要因SSH会话结束或Codex收尾推断板卡停止。

1. 使用冻结包的独立工作副本，新建唯一运行/证据目录；绝不在freeze或旧结果目录运行。
2. 复用已验证主机环境及现有field service。合并一次板卡身份/电气连接未变、队友空闲、共享真实锁、包SHA、COM7/NIC/邻居和配置服务检查。失败只停止相关硬件动作；不抢占、不改电压/跳线、不写Flash/SD。
3. 运行包的 `npu_async_board_run.py precheck` 只作离线包检查；真正 `run` 会执行SRAM/JTAG和RAM下载，只能在安全预检合格且无旧服务占用时使用。现有 `field_service.py` 负责脱离SSH存活，不增加第二套runner。
4. 重用原手动计划任务创建方式和当前SID。启动参数为 `field_service.py --manifest-sha 0802307c5db012441c761b285c02c8b397b7579e19e79f7c8832170f944af1ef --until-stop --video-fps 20`。其目录下须有 `board_package/`，且不存在旧 `board_result/`。这只是恢复命令说明，本轮未执行。
5. 20→30是sender pacing实验；实际相机约10FPS。15分钟只记录检查点，不退出。首个fatal保留原件，不自动重置、回滚或重试。

固定主机依赖在 `runtime/RUNTIME_PATHS.json`：`C:/Users/xj_desktop/c10_rc2_first_board_20261102` 下的6个qualified_runtime文件，以及原生sender和board_link。原包有硬编码路径，迁往新PC前先审阅映射；本交付没有改变已验收runner，不宣称可随意双击跨机运行。PDS安装、下载线/串口驱动和Python环境不是可以复制许可的安装包。

## 固件、PDS与回退边界

RAM固件入口0x2000，串口COM7/921600；模型权重4367段下载并读回，原PACKAGE绑定图、权重、固件及位流。采用预编译固件直接恢复，不在提交前重编译模型或固件。

PDS2025.2 build211867 / ADS，Logos2 PG2L200H-6 FBB676，顶层 `d750_b044_lcd_touch_integration`，SystemVerilog，SYNTHESIS=1，CPU125/NPU50，唯一Seed5/decon1。`project/original/async_soc.pds`、`synth.tcl`、`impl.tcl`和FDC为原件，Tcl包含执行重型任务的命令，不能为“查看工程”直接运行。工程只读审阅；路径映射见SOURCE_WHITELIST，若未来重建请在独立新候选操作。

`rollback_frozen_baseline.sbit` 是保留的09c4f5ac历史镜像，资格与当前1372955c不同。它不构成自动回退动作，也不代表本包固件可与任意旧位流混搭。实际回退使用其原R13匹配包及同一共享安全边界，必须保留本轮故障现场；当前演示正常时不回退。
