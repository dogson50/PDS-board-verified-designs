# 当前目标：op0/op1真实数值实板已PASS，继续Graph74单帧

基线为6f97071，CPU125/NPU50，位流SHA `39f00f93593ebde974316a585573b2cc1737592247355489450527edae13f32b`。真实720p三帧bank0/1/2、clean commit、R0完整区间、全像素及CRC已PASS；证据`../evidence/C10_RC2_VIDEO_THREE_FRAME_20261102/RESULT.json`。不重复视频测试，不把它升级为持续10FPS。

第二次明确授权的NPU会话已PASS：真实W0 bank0输入，CPU启动NPU完成op0/op1共162201600次MAC，CPU回读全部2457600B与独立Golden逐字节一致，两个输出CRC为10c28185/ce451e02，预处理CRC亦正确。NPU计数3675293周期，含预处理及两层计算，在配置50MHz下约73.506ms；不是Full74帧率。SoC中断到达/领取/清除/EOI通过，MIE关闭，不授予ISR重入资格。40份远端文件SHA核对、原始二进制与控制UART交叉重建见`../evidence/C10_RC2_NPU_PREFIX_BOARD_20261102/board_r2/RESULT.json`。

首次会话因主机网卡查询超过30秒而停止，零输入/零NPU启动；独立FAIL原件及35份远端SHA保存在board_r1，不覆盖。

修复仅为主机网卡查询提前至板卡访问之前；RTL、位流、9808B固件、权重及Golden不变。两次板测授权均已消耗，锁已释放、串口/配置服务已关闭，CPU停在NP0_PASS。当前位流39f00f93...未回滚、未写Flash/SD。不要重复prefix板测。

门禁：CPU真实启动NPU、MAC计数/DDR/Fence/IRQ证据、CPU回读全部2457600B输出与独立Golden逐字节一致。失败保全现场并继续离线定位；不得改Golden或假完成值。

无需新RTL/bitstream；后续板测使用同一诊断镜像、独立Full74固件与合法输入帧。实时空闲、全程真实排他锁；失败即停，不自动重试或回滚，不写Flash/SD。回滚基线为已验证39f00f93镜像，重新配置须包含在授权中。

完整Graph74已继续准备：独立INT64参考对原图74层ACT、63层RAW及所有适用Quant完全匹配；六个未激活检测头的Quant直接与冻结ACT校验。独立DFL/分类/top300/NMS参考也与原图全部计数和四个框一致，再生成与本次板测相同彩条的全图Golden（预期零检测）。9280B固件和本地/远端隔离包预检通过，8项主机故障/门禁测试通过；新固件未运行CPU仿真或实板。包SHA cc22395c...，远端c10_npu_full74_20261102_r1。用户已单独授权一次完整Graph74板测，按唯一入口执行，不复用prefix授权；结果未取得前不授予Full74实板PASS。

下一板测：同镜像CPU经UART装载3169088B真实权重/Bias（4367段物理读回CRC），仅另外初始化2368B事务尾部；各层实际产生中间结果，绝不预填Golden。一个真实CAM0彩条输入，核对74层CRC、六个头共1209600B逐字节与真实后处理。此测试不授予SD装载、face、连续rearm或生产FPS资格。静态源覆盖与既有poison仿真是初始化依据，不是新SD整机PASS。最终face上游main只读复核仍为ad736a5...，没有新checkpoint，不阻断参考模型测试。

不提频、不增PE、不改架构、不综合/P&R、不Push/Merge/Tag。旧600帧FAIL保留为持续负载未解问题，暂不阻断NPU。历史长状态已归档至`history/ACTIVE_GOAL_CN_20261102_PRE_NPU.md`及`../evidence/history/ACTIVE_PROGRESS_20261102_PRE_NPU.json`，不作为当前执行入口。
