# 125 MHz 候选 CDC/IO 定点审计结论

本轮结论：PASS，允许从当前成功布线生成匹配 bitstream 并进入共享锁内实板测试。不是整机实板 PASS；不授权 GitHub 上传。

- 原始多角 STA 与隔离 RAM 写时钟引脚审计均通过 Slow/Fast Setup、Hold、Recovery、Removal。CPU 同域 104202、DDR 同域 35827、NPU 同域 179308 个 Setup/Hold 端点保持不变，WNS 不变。CPU +532/+25 ps、DDR +484/+21 ps、NPU +1248/+31 ps（Slow Setup/Fast Hold）。
- 审计只作用于内存中的隔离 checkpoint，没有保存或改变原始物理实现。740 条所列 FIFO payload 例外均从真实 RAM/CLK 启动，没有读地址/控制例外；61 条本地读地址路径仍计时。原始报告对应为 20 条 payload 例外及 396 条读地址路径；数量变化来自 max_path 配额和例外分组变化，不能据此推断完整覆盖率。整体覆盖判断同时使用相同端点总数、实际 RAM 引脚和原始默认 STA。
- B 响应通道并未被优化消失。旧 packed-cell 例外报告 STA-3015，但原始默认报告包含 8 条 B RAM/CLK→rd_data 路径，Slow Setup +4.677 ns；实际 4 个 RAM 时钟引脚的 8 ns datapath 单独审计也通过。无效例外没有让 B 脱离默认检查，故不是漏检。保留告警及解释，不改写原报告。
- SDC-2040 来自局部 RAM payload 和慢速协议例外，不能只看文本推断整域漏检。原始/引脚审计的全部同域检查数量和余量相同；不存在整片 CPU↔DDR 的时钟组豁免。
- HDMI 27 路输出以真实反相转发像素时钟检查，共 108 条所列 Setup/Hold 路径，Slow/Fast Setup +5.548/+5.145 ns，Hold +3.119/+4.592 ns。
- SD CMD 与四条 DAT 输入各有 4 条默认计时路径。DAT 输出警告对应当前只读 SD 数据接口，不宣称 SD 写入已验证；不写 SD。SD 时钟实际为 31.25 MHz，旧约束名 sd_hs_clk_50 不代表实际频率。
- LCD、GT911、UART、HDMI I2C、MDIO、LED 和复位控制输出通过显式 20 ns datapath 预算检查（88 条所列路径），不是伪造同步外设时钟。LCD 固件至少 100 ns 数据/脉冲/保持间隔、触摸至少 2 us、MDIO 半周期约 200 ns；UART/触摸首级同步结构及后级时序保留。Timing-4086/4087 不识别为常规同步 IO delay 的告警保留，不等于这些 flight-time 路径无检查。
- DDR 引脚通过专用 PHY/IO 硬核和相应生成时钟接口检查，不给 DDR pad 随意套普通同步 IO delay；PHY 内部各相关域 Setup/Hold 通过。实际训练、物理 DDR stress 仍需本轮板测，STA 不能代替。
- clk_n 是差分参考时钟负端，rst_in 为异步按键复位；不虚构输入时钟相位。复位同步后级 Recovery/Removal 保留。R0 网络回传关闭导致以太网 TX 数据/控制为常量，无动态发送数据路径；Ethernet RX→DDR→HDMI 主通路保留并计时，真实视频尚待板测。

依据：STA_SUMMARY.json、FIFO_REPORTED_TIMING_AUDIT.json、cdc-pin-audit-r1/STA_PIN_AUDIT.json、FIFO_PIN_AUDIT.json、CHECKPOINT_AUDIT_INPUTS.json 及对应原始 rtr/日志。后续不再扩展本次诊断，直接 bitstream→Boot/DDR/NPU/测频/CoreMark→视频与触摸。
