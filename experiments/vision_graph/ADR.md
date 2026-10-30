# ADR-20261030-04：选中行复用Tile的完整图适配

状态：ACCEPTED_GRAPH_KERNEL_ONLY。正式C10、CPU、外设与物理参考不修改。

依据：Pareto组合M16已获20例两工具一致及PDS10970LUT/3333FF/54DRM/144APM，输出物理副本减少7.5DRM、非MAC APM减少19；不是整机收益或物理资格。M8为性能/面积比较，不同时展开第二条图级重构。

方案：保持原640 Graph74及TILE4/权重/Bias地址，生成按op/group索引的源地址ROM，真实Concat不在宿主复制；顺序复用一个Tile。11项非卷积使用独立窄数据通路，保持有符号饱和Add、MAX5x5的-128 padding与nearest2 Upsample。复用原post/SiLU与精确MAC，逐层对RAW/quant/activation/DDR；后处理只读取实际DUT输出。

阶段边界：先独立全图RTL+DDR行为模型，不含CPU/SD/正式共享AXI。通过后才评估原MMIO/CDC/native DMA适配及整机候选；不得把新逻辑传输测试记为旧CPU Full74或BOARD。新增ROM、缓冲和接口要计入下一次实际映射。

停止条件：任何首个数值/地址/握手/故障回归失败先保存证据并做有界定位；图级未完整通过不得整机Place/Route。完整图最多两次针对性修复，不反复整图重编；通过原型方向不等于替换正式版本。

实证：新增图级74/63/4通过，逐项RAW/Quant/Activation及DDR相等，943600个输出向量观察，无中间Golden预载。31900342周期、118631472B图读写；真实post另1209600B。22例非卷积两工具精确一致；ModelSim厂商APM验证Concat/op37/非激活Head及错误。图kernel PDS为12098LUT/3577FF/59.5DRM/135APM/0LUTRAM；不含post及native接口，不是SoC加减预测。

唯一功能修复：op37的1x1/384ch每行72槽，旧8行512深度不合法。1x1只读当前行，装载4行后其消费者不会跨strip；改为4行循环地址。3x3维持8行，物理Bank/深度不增加。原失败与新完整运行均保留。

下一边界：接原始Camera预处理、MMIO、共享native DMA、CDC和真实写响应后，才能建立新SoC功能/综合资格；目前不得Place/Route。
