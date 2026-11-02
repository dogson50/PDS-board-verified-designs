# 单次真实 NPU prefix 板测

目标：同一CPU125/NPU50诊断镜像，由CPU装入5232B真实权重/Bias，输入一帧已知彩条，NPU实际执行op0/op1，全部2457600B输出与独立Golden逐字节一致。不是重复视频资格测试，也不授予Full74、SD或face资格。

1. 实时排除占用，全程持原真实字节锁；检查COM7身份及全部包SHA。
2. 只装入已验证39f00f93...同一SRAM位流，唯一PG2L200H、DONE=1；不更改RTL/约束，不构建新位流。
3. Boot下载9808B固件，CPU仅写入实际权重/Bias；逐段物理读回CRC正确后才进入待机。没有Golden Tensor预加载。
4. 发送一帧1317包彩条，取得干净完整W0 commit后才命令CPU启动NPU；NPU直接读取W0 bank0，使用原预处理。
5. 实测两个MAC计数44236800/117964800、NPU/CPU周期、Frame ID、四个完整区域CRC、IRQ到达SoC/清除/EOI。此固件轮询领取中断，不宣称CPU ISR重入。
6. UART回传op0全部1638400B及op1全部819200B，主机逐字节比对并保留原件；任何错误即停，不自动重试或回滚。

主机期望CRC为op0 `10c28185`、op1 `ce451e02`。固件只携带权重和CRC常数；完整Golden文件仅供主机比较，绝不下载进FPGA。

安全：不写Flash/SD，不改跳线，不杀队友进程；结束关闭自己的串口/配置服务并释放锁。当前镜像和完整三帧证据冻结在6f97071。测试位流本身就是回滚镜像39f00f93...；若需恢复原三帧诊断固件，使用已冻结3032B包，须另获一次易失重装授权，不在失败时自动执行。

首次获授权会话在DONE/固件/权重CRC通过后，主机网卡查询超时，未发帧也未启动NPU；原始FAIL保存在board_r1。修复仅将原网卡查询前移至所有板卡操作前，已用故意超时回归验证零硬件访问，并在远端只读查到1Gbps链路及正确静态邻居。

修复包：`A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1/npu_prefix_board_20261102_r3/board_package`，manifest SHA67704388c6154374961e902970c2551997aa4df5e5739cfbddc91c0772c9bd21。远端隔离目录c10_npu_prefix_20261102_r2。RTL/位流/固件/输入/Golden全部不变。默认入口`npu_prefix_board_run.py precheck`无板卡访问；新单次实跑授权待答，不自动重试。
