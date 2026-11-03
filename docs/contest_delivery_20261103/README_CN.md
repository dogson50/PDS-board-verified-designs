# C10 初赛评审交付包

本包对应功能源码 `4c4e3885428c55e1f3c4b3ed02062dfd1552c1e5`，集成 CPU125MHz / NPU50MHz，COCO80 通用目标检测。`54840f8` 仅补充冻结记录，不代表新硬件。2026-11-04 提交材料采用已冻结版本，不重新综合或布局布线。

## 演示内容

真实 USB 摄像头 1280×720 → PC 采集、RGB565 转换与 UDP 发送 → FPGA RGMII、双 CRC 和 CAM0 完整帧检查 → DDR3 三缓冲 → FPGA NPU 完整 Graph74 → FPGA DFL/NMS → CPU 读取真实检测记录、保留类别/置信度并提交 OSD → HDMI 720p60。

主机不执行模型、不生成检测框、不画框。CPU 的“后处理”指检测记录管理及 OSD 提交；DFL/NMS 数值计算在 FPGA 后处理硬件中执行。COCO class 0 是 person，不是 face。

当前检测所有合格COCO类别，最多8框，没有person-only过滤。冻结固件的类别/得分规则及真实帧号实例见 `DETECTION_CLASSES_CN.md`，不是根据屏幕照片猜类别。

可展示的工程贡献：256 MAC/周期的模型特化计算通路；视频接收、显示与 NPU 消费解耦；DDR 三缓冲所有权；latest-wins 有界输入；检测框源帧序号、generation、时间戳与过期处理；双 CRC 拒收及真实 abort ACK 后的坏帧恢复。三缓冲共享一个 native DDR 仲裁口，不是三条物理内存通道。

## 包内导航

| 路径 | 内容 |
| --- | --- |
| `docs/` | 本说明、一页测量摘要MEASUREMENTS_ONE_PAGE_CN.md、详细数据口径、类别证据、运行恢复指南、许可说明、≤3分钟分镜 |
| `board_package_r1/` | 冻结运行包原件，含位流、14644B固件、3169088B权重、主机发送器、回退位流 |
| `source/tracked_snapshot_4c4e388.zip` | 已冻结的重点目录Git存档，非全部外部编译依赖 |
| `source/rtl/` | 按本次实际PDS输入和IP引用补齐的源文件；原件字节不改 |
| `project/original/` | 主工程PDS、原始Tcl、FDC和输入清单；只作审阅，不自动运行 |
| `runtime/` | PACKAGE引用的已验证锁、UART、配置与网络工具及原始目标路径清单 |
| `qualification/` | 冻结的综合、STA、CDC、Boot、管脚及15分钟证据；各自资格独立 |
| `observations/` | 本轮只读服务/进程心跳及原始遥测，非新的板测 |
| `SOURCE_WHITELIST.csv` | 逐文件原始路径、用途、目标路径、字节数与SHA |
| `DIRTY_CLASSIFICATION.csv` | 剩余工作树变更分类；不包含自动清理动作 |
| `PACKAGE_CONTENTS.json` | 本交付包内容收据，不代替唯一工程进度账本 |

位流 SHA256：`1372955c65d823bbba988a6f3e3188cae7fad433c3f6252d30af33ba42151f55`。

固件 SHA256：`6c882ac9b585c07812df013fe8f4ee17da264de6a9104ea48f7c6cf91b0e15b0`。

权重 SHA256：`2fc12213aa588516f148c533d5cf0072bc0e45c9284590440add9f96c0ba3bd5`；权重布局及4367段传输描述由运行包 `PACKAGE.json` 和 `full74_config.h` 绑定。

## 官方CPU指标与当前演示分开

官方CPU评价包括CoreMark/MHz、最高频率、CoreMark/LUT，CoreMark应运行至少10秒。独立CPU历史版本 `09940a06b369b19b4dd9daefbb8b5f2a650d4f02` 的约175.015MHz、5.351276755 CoreMark/MHz，只是独立成果索引，不是此位流成绩。本次集成CPU125MHz的CoreMark尚未测量，不能借用独立CPU175或V1成绩填表。保留历史证据入口 `docs/HISTORY_INDEX_CN.md`，本轮不占板补跑。

## 必须保留的边界

当前真实推理约1.31FPS，USB到OSD ACK约0.86秒；连续视频不等于实时检测。用户口述确认“背景连续更新，框延迟后跟随”，尚未提交实拍视频。15分钟检查点通过不等于无限稳定或最终终止验收。

Face、10FPS推理、曝光到光子延迟、集成CoreMark、检测精度/AP、最坏DDR服务延迟和撕裂/DDR冲突计数未验收。115个未约束外部IO和19ps最小Setup余量保留；内部STA不是完整外部板级签核。物理CRC首因UNKNOWN，已证实的是坏包过滤、帧abort及后续运行恢复。

完整原始PDS数据库仍位于冻结说明记录的位置，不随包重复复制，也不原位打开写入。源码中原有绝对路径和相对ROM路径原样保留，`SOURCE_WHITELIST.csv`提供映射；本包没有宣称“换目录重新构建已验证”。恢复演示直接使用合格位流，后续移植PDS须在独立副本改路径并重新验证。

实际PDS列出167个直接输入，随包另收录IP源码、头文件和ROM等引用依赖，共274个文件。`source/rtl/legacy_core/riscv_defs.v`是从已追踪核心目录补齐的旧include，不是新增硬件或另一次编译资格。IDF只收source依赖，PDS自动生成数据库不列入源代码白名单。`tools/package_contest_delivery.py`为本轮离线打包工具，其内容收据模式可复用现有staging，无需再次访问远端；原始候选/冻结目录只读。

正式技术报告由ChatGPT另行整合；本包数据表、镜头脚本和原始证据供报告引用。实际录像是当前剩余的现场动作，见 `VIDEO_SHOTLIST_CN.md`。
