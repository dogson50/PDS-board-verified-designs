# v0.5.0 集成候选交付状态

当前交付为 **r12 / CANDIDATE_UNVERIFIED**，已上传GitHub `main`。生产实现、候选Bitstream、中文文档、真实RTL仿真以及CPU侧实板证据均已提交。初次上传包含 `a86aea8`（系统集成）、`3886fc3`（200 MHz时序及并发验证）、`404afbc`（CPU侧实板验收），随后补充本状态清单。没有创建verified tag或GitHub Release。

| 原目标 | 当前结果 | 可核对证据 |
|---|---|---|
| 独立版本整合B044与C09 | 完成；单一DDR3/PHY、共享DMA，CPU/Cache/L2/UART/SD、W0/R0/HDMI及回传；NPU=0 | [架构及地址表](architecture.md)、project/snapshot/source |
| UDP/RGMII→W0→DDR→R0→HDMI像素链路 | RTL仿真PASS；两帧720p共1843200像素一致 | [验证矩阵](verification.md)、evidence/sim/rtl_20261014_201138_149548_43492 |
| CPU/Cache/UART/SD/视频并发 | RTL仿真PASS；1440次SD读取，22427次W2握手与W0/R0重叠 | 同上；使用功能DDR模型，并非DDR PHY电气仿真 |
| 帧边界、错误包、复位恢复和缓存维护 | PASS；错误FCS/不完整帧、三槽轮转、三轮复位、L2独立参考12000操作/7次全维护 | [验证矩阵](verification.md) |
| PDS 2025.2完整综合及P&R | 完成；CPU目标200 MHz，已报告Slow/Fast六类检查及max-delay路径均PASS | [时序/资源报告](ppa.md)、evidence/build/r12 |
| 资源预算 | LUT28005、FF26723、DRM162/415；相对早期集成r3节省157个DRM网格 | evidence/build/r12_acceptance.json |
| 新Bitstream与输入/证据SHA256 | 完成；404项生产输入与r12构建一致；完整日志/压缩报告保留 | evidence/build/selected_build.json、INPUTS_SHA256.json、evidence/EVIDENCE_SHA256.json |
| CPU侧实板基础验收 | PASS；三次易失下载Done=1，Boot/UART/SD/128 KiB DDR应用、五项Cache/L2应用 | [实板报告](board_results.md)、evidence/board/ACCEPTANCE.json |
| CoreMark实板长测 | PASS；四次10000迭代，各约24秒；Boot2.07677、DDR2.07258 CoreMark/MHz，与C09基线基本一致 | evidence/board/board_coremark/RESULT.json |
| 冻结父版保护 | 完成；B044的320项与C09的1142项SHA256一致，B044/C09/R17目录未修改 | evidence/PARENT_SHA256.json及Git提交范围 |
| GitHub候选上传 | 完成；main普通推送，无强推，无verified tag | evidence/GIT_PREFLIGHT.json |

## 未完成项目

| 项目 | 状态与原因 |
|---|---|
| 无摄像头测试帧的实板视频回传 | PENDING；最后一次远端检查中，169.254.82.148地址不存在、直连视频网卡未就绪，UDP5001由进程7568占用；未改网络或抢占端口 |
| 真实PC摄像头30/60秒传输、物理HDMI画面、实际FPS、实板端到端像素一致性 | PENDING；缺少相应硬件链路和画面证据 |
| CPU＋连续视频＋SD实板并发压力及长时间温度/恢复测试 | PENDING；目前联合负载成绩来自RTL仿真，不能当作实板PASS |
| HDMI/RGMII TX外部接收器时序预算、全部板级IO签核 | PENDING；仍有37个无input-delay和122个无output-delay端口及1项virtual-clock诊断，需按厂商PHY与外部器件分别审查 |
| 完整DDR PHY/DRAM电气模型、封装顶层系统仿真 | 未完成；当前联合仿真用真实AXI CDC与功能DDR模型，CPU侧实板DDR已通过 |
| 正式verified tag / Release | 等待全部正式实板验收，不提前发布 |

其他限制：本候选以1280×720为目标；640宽附加实验暴露4KiB突发跨界，其他几何未验收。NPU=1不在本阶段范围。CoreMark每个位置/种子本轮一次长测，不等于长期重复性或CPU＋视频性能数据；一次迭代ModelSim CoreMark仍只用于功能CRC。

最高收益后续工作是恢复不占用他人资源的视频网口与接收端，先用本轮bit发送确定性RGB565帧验证回传，再完成真实摄像头、物理HDMI和CPU联合压力。并行补齐外部IO预算；保持CPU200目标和现有功能，不通过宽松约束消除未验证项。操作入口见[上板计划](board_acceptance.md)。

候选bit SHA256：`4b19f871c35c16441bc5ffaded6afb4028de71f528dd52b189aa1bf240bf8b58`。
