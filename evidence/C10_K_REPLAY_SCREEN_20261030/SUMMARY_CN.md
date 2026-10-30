# Whole-K Replay 唯一候选

两个物理16×16 Tile依次执行四个逻辑Tile的完整K，保留已有A/B缓存至第二遍结束；首遍结果暂存16×32×32bit LUTRAM，按原32包顺序与第二遍合并。不使用已淘汰的逐产品反馈恢复网络，正式Compute/前端未替换。

| 模块实测 | 冻结Compute | 候选r2 |
|---|---:|---:|
| LUT | 14151 | 7069 |
| FF | 36572 | 4026 |
| LUTRAM | 0 | 224 |
| DRM | 0 | 0 |
| APM | 515 | 258 |

PDS模块综合47.422秒，实际VM层级展开与SNR资源相符。综合估计Setup +15.416ns、Slow Hold +0.536ns，仅模块估计，不是物理STA。所有原始VM/ADF/SNR保留在外部`experiments/k_replay_r1/compute_r2/module_synth`，索引见`r2/SYNTHESIS.json`及`r2/MODULE_TIMING.json`。

厂商APM ModelSim与独立C++ Verilator驱动各通过416个数值包、15条命令、三模式、K1/2/33/2304、signed24双向溢出、背压及半途/阻塞输出复位。ModelSim suite9127→18655周期，吞吐代价明确；全图周期和实际DDR流量仍待新Full74，不由模块预测代替。

真实RGB K27及generic双Context K16/32生产者：ModelSim/Verilator各通过321个原始向量与两遍642个候选向量逐bit比较，双Context驻留、三stripe复用及停顿数据保持。两工具驻留采样698/699，不声明逐周期一致。此测试没有MAC/post/largeK/native144或半途前端复位资格；见`r2/FRONTENDS_DIRECTED.json`。同源前端在`frontends_r3`，仅对baseline/candidate同时前移两个声明以兼容ModelSim，不改表达式。

已保留首错：r1有限整数除模使PDS残留bmsSREM；r2改位移/掩码后重验。初次VM解析漏带属性实例，只重读原网表修正，未重跑综合。SV timed-task Verilator三种构建均host SIGILL，生成coroutine中的ud2有证据；改用独立C++数值驱动通过，不掩盖原失败。前端r1声明编译失败；r2双权重写激励违反生产单写端口，r3只修激励串行装载后通过。原Full74准备因CRLF脚本在编译前失败，保留原目录，新`full74_r2`使用LF。

当前结论：KEEP至新Full74门禁，尚无整机综合、Place、Route或物理改善资格。原始CPU125/NPU50 fanout128物理参照不变。新Full74合并只读DDR驻留观察，保留原Golden，不重复旧Full74；失败立即保全首因。通过后才允许一次整机综合及同Seed5/decon1 Place，不能将模块资源相减当作整机结果。

复现入口：`tools/run_c10_k_replay_r2.py`的`directed`、`verilator-cpp`、`synth`、`frontends`、`full74-*`阶段。每阶段拒绝覆盖既有输出；执行前核对对应PREPARED/SHA及外部路径。已完成阶段不重复运行。
