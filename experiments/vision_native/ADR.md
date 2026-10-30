# ADR-20261030-05：专用图接入原native DMA

状态：KEEP_ARCHITECTURE_ROUTE_COMPLETE_STA_BLOCKED。新74/63/4、两响应故障、两工具控制、endpoint及整机PDS、正确Boot INIT、一次Place及唯一Route均完成；新CPU执行/同次SD推理/STA/板测仍待验证。只修改隔离候选，原SoC、CPU/Cache/外设、上游与冻结物理证据不变。

依据：ADR-04新图74/63/4及kernel PDS通过。下一成本不是再缩MAC，而是复用原控制、CDC、共享DMA、输入转换及真实写响应，形成合法整机替换边界。

方案：原6客户端tagged read engine保持不变，unused客户端静态绑零；复用原Camera reader/frozen ingress、RGB/TILE4 mirror、post、MMIO CDC。新增128bit输出成对打包器，32B对齐native地址，首尾16B用真实WSTRB，4KiB分界及最后B/Fence ACK后才返回完成。复用原writer，不发明第二个DDR master。

兼容边界：原固件硬编码peak1024，局部M16真实峰值256，必须在隔离固件明确适配，不伪报1024。原固件在op0可见时检查op1产品数，因此两个前缀顺序算完后才发布op0，ACK后发布op1；不能用静态预期计数伪造已完成。正式endpoint仍one-shot，连续帧资格不继承。

门禁：打包器对实际DMA4DDR/AXI DDR模型两工具验证，含半字/4KiB/背压/错误/复位；随后真实原始图像和完整图native+共享DMA验证，再进行候选整机综合。无完整合同不得Place。前级失败有界定位两次，记录首因，不扩大新候选。

实际取舍：整机DRM392.5→241.5、APM569→156、LUT102318→54716、FF100719→47977、LUTRAM9521→5501。新74图在50MHz独占DDR模型32.566571M周期（约0.6513s，非板级FPS），以延迟换取局部行复用、窄输出和删除旧全局存储/退休结构。唯一同约束Place最坏拥塞-13.73%，>100/>200窗口-57.32%/-71.43%，线长-69.76%；绝不能由模块APM下降推断本结果。

实际物理结果：唯一Route在307.672秒内完成，0未布线、0重叠节点，route ADF及原Place SHA保留。布线后CPU/NPU同域Setup最差+0.446/+1.186ns、Hold最小+0.014/+0.013ns；全局STA仍有RGMII Gray指针同步第一级、NPU IRQ/DDR FIFO跨域、DDR PHY输出Hold及IO合同缺口。KEEP架构且不再增加Place/Route；下一项集中签核这些路径，禁止笼统false path。6个>200% Place热点是风险估计，实际Route成功证明其不是绝对否决条件；同样不能将Route成功当STA或板级资格。
