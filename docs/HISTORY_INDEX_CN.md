# 历史成果索引

V1 首页仅展示当前独立封存版。以下历史版本、证据和许可原件保留。

| 成果 | 入口 | 说明 |
| --- | --- | --- |
| D750 175 MHz CPU | `feat/d750-l2-fmax`，`09940a06b369b19b4dd9daefbb8b5f2a650d4f02` | 独立 CPU，实测约175.015 MHz，5.351276755 CoreMark/MHz；不是 V1 整机 |
| 175 MHz 物理实现 | `A:\PDS-D750-lab-20261020\real175-seed2-decon0-route-h20-10` | 原 PDS、已布线 ADF、sbit 保留；验证归档在 CPU 工作树 `experiments/d750-baseline-20261019/evidence/fmax_20261020` |
| D750 170 MHz LCD/触摸 | [v0.5 LCD](../designs/v0.5.0-d750-lcd-touch-freertos-o3) | V1 仍依赖其共享锁/打包工具 |
| D750 170 MHz CPU | [v0.4 CPU](../designs/v0.4.0-d750-d715-cpu170) | 历史 CPU/DDR 验证 |
| B044 摄像头视频 | [v0.2 B044](../designs/v0.2.0-r0-ethernet-camera-720p/README_CN.md) | 已验证 Ethernet/DDR/HDMI；V1 仍依赖 native sender 与传输工具 |
| C09 / S30 | [v0.4 C09](../designs/v0.4.0-c09-cache-regions-npu-optional)、[v0.3 S30](../designs/v0.3.0-s30-standard-l2-r17) | 历史独立成果，不替代 V1 验收 |
| CPU/视频旧集成 | [v0.5 集成候选](../designs/v0.5.0-cpu-ethernet-hdmi-integrated) | 代码/工具来源；不继承其验证资格 |
| 初始 DDR→HDMI | [v0.1](../designs/v0.1.0-ddr2hdmi-720p60-colorbar) | 历史色条工程 |

未确认队友使用情况的旧分支和受保护工作树不删除，详情见[审计清单](V1_ARCHIVE_AND_CLEANUP_CN.md)。不为了清爽删除仍被 V1 引用的历史目录。
