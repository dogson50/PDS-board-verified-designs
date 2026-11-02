# 当前目标：op0/op1真实数值实板已PASS，继续Graph74单帧

基线为6f97071，CPU125/NPU50，位流SHA `39f00f93593ebde974316a585573b2cc1737592247355489450527edae13f32b`。真实720p三帧bank0/1/2、clean commit、R0完整区间、全像素及CRC已PASS；证据`../evidence/C10_RC2_VIDEO_THREE_FRAME_20261102/RESULT.json`。不重复视频测试，不把它升级为持续10FPS。

第二次明确授权的NPU会话已PASS：真实W0 bank0输入，CPU启动NPU完成op0/op1共162201600次MAC，CPU回读全部2457600B与独立Golden逐字节一致，两个输出CRC为10c28185/ce451e02，预处理CRC亦正确。NPU计数3675293周期，含预处理及两层计算，在配置50MHz下约73.506ms；不是Full74帧率。SoC中断到达/领取/清除/EOI通过，MIE关闭，不授予ISR重入资格。40份远端文件SHA核对、原始二进制与控制UART交叉重建见`../evidence/C10_RC2_NPU_PREFIX_BOARD_20261102/board_r2/RESULT.json`。

首次会话因主机网卡查询超过30秒而停止，零输入/零NPU启动；独立FAIL原件及35份远端SHA保存在board_r1，不覆盖。

修复仅为主机网卡查询提前至板卡访问之前；RTL、位流、9808B固件、权重及Golden不变。两次板测授权均已消耗，锁已释放、串口/配置服务已关闭，CPU停在NP0_PASS。当前位流39f00f93...未回滚、未写Flash/SD。不要重复prefix板测。

门禁：CPU真实启动NPU、MAC计数/DDR/Fence/IRQ证据、CPU回读全部2457600B输出与独立Golden逐字节一致。失败保全现场并继续离线定位；不得改Golden或假完成值。

无需新RTL/bitstream；新板测范围：同一诊断镜像易失配置、相同固件、一个合法输入帧及两层NPU运算。实时空闲、全程真实排他锁；失败即停，不自动重试或回滚，不写Flash/SD。回滚基线为已验证39f00f93镜像，重新配置须包含在授权中。

op0/op1通过后继续完整Graph74单帧：复用已有静态权重装载，保留真正必需的scratch初始化，使用原图数值Golden及真实后处理；随后再做SD、rearm和摄像头。Face缺件不阻断参考模型硬件计算，COCO80不可冒充人脸模型。

不提频、不增PE、不改架构、不综合/P&R、不Push/Merge/Tag。旧600帧FAIL保留为持续负载未解问题，暂不阻断NPU。历史长状态已归档至`history/ACTIVE_GOAL_CN_20261102_PRE_NPU.md`及`../evidence/history/ACTIVE_PROGRESS_20261102_PRE_NPU.json`，不作为当前执行入口。
