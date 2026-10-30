# M16专用Graph74：图级通过，继续接口集成

**KEEP图kernel，整机INCOMPLETE。** 新RTL在一次执行中完成74项、63卷积、15,097,600项RAW/Quant/Activation分别核对、17,555,200B实际输出，以及生产DFL/NMS的4条完整检测记录。只预载静态权重/Bias及6,553,600B TILE4输入，没有预载中间答案；尚不含CPU/SD/native DMA/CDC或原始Camera预处理。

实测31,900,342周期，读101,076,272B、写17,555,200B，AR58452、AW/B8316；post另读1,209,600B/4725命令。约0.638s@50MHz只是独占逻辑传输模型，MAC平均利用率约53.5%，不是共享DDR或板级FPS。旧C10约534万周期的传输/预处理边界不同，不能当同口径周期测量；串行吞吐代价仍须在native测试量化。

真实PDS2025.2/PG2L200H-6/FBB676/50MHz，85.203秒：LUT12098、FF3577、DRM59.5、APM135、LUTRAM0，含静态调度/Concat ROM、M16和非卷积，不含post、MMIO、DMA/CDC及SoC。Setup/Hold综合估计+1.071/+0.619ns，非物理STA。较组合M16单模块多5.5DRM；固定图常量传播使非MAC APM进一步减少。实例/端口见`GRAPH_RAM_MAPPING.json`；完整VM/ADF/SNR保留外部，在`RESULT.json`逐项SHA索引。

唯一RTL修复：op37为1x1/384ch，旧8行×72槽超512深度，合法性拒绝。1x1无跨行消费者，改4行环形；3x3仍8行，未增RAM。原失败、新通过均保留。22例非卷积两工具周期/字节/事务/CRC精确一致；ModelSim厂商APM对Concat/op37/非激活Head、非法命令、RRESP/BRESP通过。

正式RTL未替换。下一项只推进原共享native DMA/CDC、MMIO及Camera预处理适配，再核验整机功能与PDS；无新SoC/Place/Route/STA/bitstream/板测资格。复现入口`experiments/vision_graph/run.py`；旧r17/V1/CPU175及所有失败证据保留。
