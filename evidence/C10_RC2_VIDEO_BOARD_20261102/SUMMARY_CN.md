# RC2完整720p单帧实板通过

本次受控一帧已通过，现场反馈“屏幕出现彩色条纹”。不是连续视频、NPU推理或最终人脸演示资格。位流SHA `39f00f93593ebde974316a585573b2cc1737592247355489450527edae13f32b`；原始36份记录路径/SHA见`RESULT.json`，失败原件不覆盖。

```text
Ethernet/FCS → Packet Slot → CAM0/Admission → W0/FIFO → AXI/DDR → commit → R0 → HDMI
  无错误/丢弃       1317包/921600像素       1440块    7200 AW/B     1    有take   彩条可见
```

- 全帧921600像素逐字正确，CRC `1a0dabc3`；115200 native beats；FCS/drop/overflow/abort/BRESP错误增量均0。R0 take=20082259，首像素事件22次；域快照不具有全局同周期顺序。
- 网络Frame ID=0；本地RFIFO commit序号=1。原runner错误要求两者相等，记录FAIL/exit1；真实RTL每次clean commit递增本地序号。只修复主机判据，7项离线回归拒绝错误ID、陈旧descriptor、缺包/像素/分块等。RTL、位流、刺激及Golden未改。原始FAIL及既有两帧RTL独立ID证据保持。
- 旧600帧实验只有5760像素连续正确仍为FAIL；此次单帧成功不能证明该历史根因。下一步检查发送/启动/负载条件差异并准备有界三帧，禁止靠重复发送碰运气。
- 同源综合57971 LUT/51416 FF/241.5 DRM/156 APM；最终Route Opt62320 LUT/50758 FF（含物理const/bypass，两阶段不能混比）。100033网络全通；Slow CPU/NPU Setup +0.354/+0.293ns，Fast DDR Hold +0.009ns，HDMI27×4覆盖；独立DRC及完整外部IO未正式签核。
- CPU125/NPU50保持。网表可达CPU/Cache/Boot/SD/DDR/Ethernet/Video/HDMI/Touch/NPU/DMA；旧四阵列1024MAC改为局部256MAC/周期复用，74算子/63卷积未删，完整模型与连续rearm仍为既有SIM资格。参考32,566,571周期、理想1.535FPS，不是实板性能。
- 上游main `ad736a5e...`未发现face/checkpoint；当前COCO80类不是最终face。SD同次Graph74、NPU真实权重算子/完整模型及检测框仍待实板，模型缺件不阻塞最小算子验证。

一次配置/发送授权已消耗，串口及服务关闭、真实锁释放，保留诊断SRAM态，未写Flash/SD、未回滚。下一唯一板测任务：现有位流有界三帧（不同ID、缓冲轮转、逐帧CRC/commit/R0、异常与恢复），离线预检后另请授权；不新综合/P&R/提频。
