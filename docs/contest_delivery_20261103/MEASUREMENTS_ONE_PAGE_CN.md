# C10 初赛演示测量摘要

功能源码 `4c4e388`，CPU125MHz / NPU50MHz，COCO80通用目标检测。位流SHA256：`1372955c65d823bbba988a6f3e3188cae7fad433c3f6252d30af33ba42151f55`。

以下运行指标来自2026-11-03 19:42:07只读服务快照，累计4273.390秒；资源/STA来自该位流自己的冻结报告。

| 项目 | 实测值或明确状态 |
| --- | --- |
| 输入 / 主机分工 | USB 1280×720；PC仅采集、RGB565转换与UDP发送，无推理/画框 |
| USB真实读帧 / UDP完成帧 | 10.0640 / 10.0623 FPS；请求30FPS，未达到实际30FPS |
| HDMI内容更新 / 扫描 | 10.0243 FPS / 59.9996 Hz；计数域不同 |
| 完整Graph74完成 / NPU平均FPS | 5595次 / 1.30939 FPS；最近32次稳态1.30956 FPS |
| USB-read→OSD ACK | 平均0.86461秒；不等于曝光到光子延迟 |
| 检测框源帧年龄 | 平均807.62ms，最大954ms |
| 长期运行检查点 | 990.781秒时1295次推理；15分钟后未自动退出 |
| DDR clean commit | 最新推理快照42839；主机累计发送42999，两者非原子锁存 |
| CRC / CDC过滤 / abort ACK | raw157、staged157 / 157 / 157；155个恢复事件覆盖157帧，不能相加为314坏包 |
| 其它错误 / 掉帧 | fatal=null；NPU主动跳过37237个已提交旧帧；USB覆盖9帧；DDR冲突/撕裂未测 |
| 模型 / 检测策略 | 4.371456GMAC/次；全部合格COCO类别，score≥约0.40，最多8框；person不是face |
| 帧缓存 / 权重 | 3×3686400B BGR0；权重/Bias3169088B；三缓冲共享单native DDR仲裁口 |
| LUT / FF / DRM / APM | 58114 / 52907 / 242.5 / 156；NPU256 MAC/周期 |
| Slow Setup / Hold WNS | +0.019 / +0.052ns；余量很小 |
| Fast Setup / Hold WNS | +0.429 / +0.039ns；153脚、Boot INIT及既定CDC覆盖通过 |
| PHY / 外部IO | 实读0x001cc916（RTL8211F）；115个未约束外部IO，未完整签核 |
| 现场观察 | 用户确认“背景连续更新，框延迟后跟随”；提交用实拍视频待录制 |
| CPU官方指标 | 集成CPU125同位流CoreMark未测；独立CPU175历史成绩单列，不能套用 |

读数来源：`observations/HOST_PROCESSES.json`、`qualification/`。服务为until-stop；本次只读观察没有新开UART/JTAG、重烧、重启或停止服务。流量尾差不是独立的丢包测量；`frame_bad`是事件计数，不能当作坏帧数量。

未验收：Face、10FPS推理、准确率/AP、曝光到光子延迟、DDR最坏服务deadline/冲突/撕裂仪表、完整外部IO。物理CRC首因仍UNKNOWN，软件恢复不代表PHY根因修复。详细口径见 `DATA_TABLE_CN.md`，真实类别实例见 `DETECTION_CLASSES_CN.md`。
