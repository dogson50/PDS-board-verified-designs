# RC2 三帧实板

- PASS：一次39f00f93诊断SRAM配置/DONE=1，同一sender进程，帧间无FPGA/CPU复位。
- 网络ID0/1/2、本地commit序号1/2/3、bank0/1/2；各1317包、921600像素、1440分块、115200 native beats、7200 AW/B。
- 每帧clean commit、稳定新描述符R0完整区间通过；FCS/丢包/溢出/abort/BRESP错误增量全部0。
- 停流后首次CPU读三个bank，全像素匹配；CRC依次1a0dabc3、6144d529、56a4c0a3。
- 58份远端文件SHA核对、53份原始记录归档；串口/服务已关闭、字节锁释放，无Flash/SD写入或自动回滚。
- 范围：ACK门控三幅好帧；不是持续10FPS、bank2→0回绕、坏帧实板恢复或NPU推理通过。此轮未新增现场逐图确认。
- 旧600帧FAIL保持：sender和20us包内节拍相同，位流/启动及持续负载不同；持续收包恢复或旧RX物理裕量仍只是待证假设。
- 下一项：现有位流的真实权重op0/op1 prefix数值板测；先完成离线Golden及固件，不冒称Graph74/SD/face实板。
