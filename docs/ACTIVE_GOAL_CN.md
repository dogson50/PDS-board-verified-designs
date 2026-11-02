# 当前状态：完整Graph74单帧真实数值实板已PASS

基线为6f97071，CPU125/NPU50，位流SHA `39f00f93593ebde974316a585573b2cc1737592247355489450527edae13f32b`。真实720p三帧bank0/1/2、clean commit、R0完整区间、全像素及CRC已PASS；证据`../evidence/C10_RC2_VIDEO_THREE_FRAME_20261102/RESULT.json`。不重复视频测试，不把它升级为持续10FPS。

第二次明确授权的NPU会话已PASS：真实W0 bank0输入，CPU启动NPU完成op0/op1共162201600次MAC，CPU回读全部2457600B与独立Golden逐字节一致，两个输出CRC为10c28185/ce451e02，预处理CRC亦正确。NPU计数3675293周期，含预处理及两层计算，在配置50MHz下约73.506ms；不是Full74帧率。SoC中断到达/领取/清除/EOI通过，MIE关闭，不授予ISR重入资格。40份远端文件SHA核对、原始二进制与控制UART交叉重建见`../evidence/C10_RC2_NPU_PREFIX_BOARD_20261102/board_r2/RESULT.json`。

首次会话因主机网卡查询超过30秒而停止，零输入/零NPU启动；独立FAIL原件及35份远端SHA保存在board_r1，不覆盖。

修复仅为主机网卡查询提前至板卡访问之前；RTL、位流、9808B固件、权重及Golden不变。两次板测授权均已消耗，锁已释放、串口/配置服务已关闭，CPU停在NP0_PASS。当前位流39f00f93...未回滚、未写Flash/SD。不要重复prefix板测。

门禁：CPU真实启动NPU、MAC计数/DDR/Fence/IRQ证据、CPU回读全部2457600B输出与独立Golden逐字节一致。失败保全现场并继续离线定位；不得改Golden或假完成值。

完整Graph74随后获得独立单次授权并实际PASS；证据`../evidence/C10_RC2_NPU_FULL74_BOARD_20261102/board_r1/RESULT.json`。CPU装载3169088B真实权重/Bias，4367段均物理读回CRC正确，只另清零2368B事务尾部，没有预加载计算输出。一个真实CAM0彩条经W0/DDR/预处理进入NPU，74层CRC全部一致，六个检测头1209600B全部逐字节一致，实际后处理8400位置、零检测与独立Golden一致。实算4371456000次MAC；IRQ领取/清除观察73次；视频/AXI故障增量0。49份远端文件SHA及原始UART/回读数据重建通过。

Full74固件9280B、SHA a994f989...；包SHA cc22395c...，远端c10_npu_full74_20261102_r1。NPU活动窗口36505911周期（配置50MHz约730.118ms），整次计数757530390周期包含逐层CPU CRC、调试命令和日志，不能宣称生产FPS。该次授权已消耗；串口/配置服务关闭、真实锁释放，保留同一SRAM位流和N74_PASS终态，未回滚、未写Flash/SD。无需RTL修改或新综合/P&R。

这是真实参考COCO80模型单帧计算资格，不是SD装载、face、连续rearm、ISR重入或非零检测框实板资格。独立INT64参考先对原图74层ACT、63层RAW及适用Quant逐字节验证，后处理先对原图四个框全字段验证，再生成新彩条Golden；不能把原图四个框说成已在板上算出。下一项最有价值板测是有真实目标的参考图像→Graph74→CPU读取非零检测记录→OSD更新；先离线准备该输入的预处理/数值Golden及固件，再申请一次明确授权。最终face上游main只读复核仍为ad736a5...，没有新checkpoint，不阻断参考模型工作。

不提频、不增PE、不改架构、不综合/P&R、不Push/Merge/Tag。旧600帧FAIL保留为持续负载未解问题，暂不阻断NPU。历史长状态已归档至`history/ACTIVE_GOAL_CN_20261102_PRE_NPU.md`及`../evidence/history/ACTIVE_PROGRESS_20261102_PRE_NPU.json`，不作为当前执行入口。
