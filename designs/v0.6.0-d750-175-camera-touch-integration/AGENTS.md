# D750 175 MHz 摄像头/触摸整合候选规则

- 只在本目录开发；`main`、历史 verified 目录、v0.5 和队友 CPU 分支保持冻结。
- D750 175 MHz CPU-only、D750 LCD/GT911 和 B044 视频的证据分开记录；新整合版必须重新验证。
- NPU 保持关闭。不要把 C09 200 MHz 或 NPU-on 的时序/板测结果继承到本候选。
- 主机端默认使用远端 Windows USB 摄像头 index 0、`169.254.82.148 -> 169.254.82.2:5000`；不要在 Rubber 上伪造板卡实测。
- PDS 流程串行运行并使用已有共享锁；不删除其他工作树、不写 Flash/SD。
- 重要提交使用 Conventional Commits，README 和实验记录使用中文。
