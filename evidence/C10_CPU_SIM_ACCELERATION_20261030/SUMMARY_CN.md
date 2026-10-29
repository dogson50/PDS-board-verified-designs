# CPU/SD仿真执行加速

同一固件、SD镜像、133632B实际DDR窗口及全部断言，ModelSim202.218秒与Verilator33.203秒的CPU周期、SD/AXI事务、CRC和完成标记逐项相同，提速6.09倍。BRESP17.657秒、ZERO破坏32.859秒均被实际CPU拒绝。默认编译9.235秒。

仅移除CPU-only仿真的全局public-flat-rw；隔离AXI2SD默认参数80替代Verilator不支持的多层defparam，与ModelSim有效参数相同。正式RTL、固件和协议没有修改。O3同输入31.031秒通过，额外收益约6.5%，不再扫描编译参数；其首份原始日志名称expected.memh.*来自已修复脚本变量，cwd/metrics/done已核对。

资格仍为裸机CPU125/RTL_DDR_MODEL窗口，不是完整模型、FreeRTOS、NPU或BOARD。全量执行必须使用不混叠的DDR地址模型并实际写入全部ZERO。保留两个ext4编译目录供后续复用，本阶段没有清理这些依赖。
