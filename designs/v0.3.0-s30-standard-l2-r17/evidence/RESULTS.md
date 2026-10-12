# R17：R16 DCache地址预计算 + R14独立无CE ICache地址寄存器

结论：保留为下一轮时序候选，尚未达标；R9仍为功能回归基线。R17只组合两项改动，不含R12/R13/R15。

## 结构变化

1. dcache_core.v：与R16完全相同，提前准备正常/驱逐地址，晚到控制做最后选择；R16实际映射证明原两级选择融合成LUT5。
2. icache.v：与R14完全相同，lookup_addr_q设置syn_preserve/syn_keep/syn_useenables=0；R17网表确认32个独立GTP_DFF_C，无CE。

均无新增流水周期；预计周期性能不变，未实测CoreMark。原5ns约束及其他约束未改，源码哈希全部匹配；默认综合策略，16线程上限。

|指标|R9|R16|R17|
|---|---:|---:|---:|
|主域slow setup WNS/ns|-0.121|-0.106|-0.024|
|TNS/ns|-6.446|-6.264|-0.048|
|违例端点|58|65|2|
|LUT|21604|21704|21663|
|FF|25797|25797|25799|
|DRM|145|145|145|
|Latch|0|0|0|

R16综合用时2分13秒，R17用时2分15秒。R17相对R9增加59 LUT、2 FF，BRAM不变。

## 剩余路径

仅两个主域slow setup负裕度端点：DCache u_core/mem_addr_m_q[13] -> u_axi/u_req/count_q[0]/CE和count_q[1]/CE，各-0.024ns。完整路径见FAILING_PATHS.txt。

Fetch相关导出最差+0.003ns，ICache lookup_addr_q最差同为+0.003ns，裕度很小；涉及L2的导出最差+0.140ns。局部正裕度只限本次综合和有限导出报告，不能代表P&R余量。

建议下一轮从R17研究DCache AXI请求队列count_q的CE组合锥，同时关注Fetch 3ps的脆弱裕度。不要把2个违例端点当作已经过关。

本轮仅编译综合：未新增功能仿真、未布局布线、未上板。R9历史仿真不能冒充R17验证结果，综合估算不能作为200MHz物理签核。DDR等其他时钟的既有报告保留，未修改例外约束。

证据：COMPARISON.json、LINEAGE.json、decision.json、FAILING_PATHS.txt、changes.diff、source_sha256.json、console.log、prj_tasks/syn_1/synthesize下原始snr/vm。
