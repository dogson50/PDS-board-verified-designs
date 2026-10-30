# 行复用候选：模块闭环完成，选M16组合版进入图级适配

所有新候选均通过20例ModelSim厂商APM/Verilator独立驱动；周期、事务、CRC精确一致。包含原52480项RAW/quant/activation参考、12行环形复用、两项高地址重定位、5项尾界/offset拒绝、RRESP/BRESP/RLAST/超时及中途reset恢复。

|候选|LUT|FF|DRM|APM|50MHz综合Setup|决定|
|---|---:|---:|---:|---:|---:|---|
|冻结r1（不重跑）|11366|3354|61.5|163|+0.684ns|参考，旧150APM上限废止|
|单输出读端口|11288|3218|54|163|+0.589ns|不单独集成|
|递推AGU|11116|3469|61.5|144|+1.594ns|被组合版支配|
|AGU+单读，M16|10970|3333|54|144|+1.594ns|KEEP，进入图级适配|
|AGU+单读，M8|6674|2405|54|80|+4.739ns|面积备选，暂不第二次图级重构|

输出1280×128缓存从16个物理RAM实例/15DRM降为8个/7.5DRM，所有候选的输入仍32DRM、权重14.5DRM。M8虽减输入Bank数16→8，但深度512→1024、物理实例仍32个，不能宣称RAM节省。AGU消除19个顶层地址APM，仍有16个配置/统计APM。

M16三项候选的全部正例周期及DDR字节/命令一致。M8的实际op0片段12150→14796周期，op9的12行23553→41192周期，DDR字节及命令不增加。完整帧预算在COMPARISON.json中单列，非实测FPS。M8不能满足640/5FPS，M16的理想计算上限也仅2.93FPS；最终模型/输入尺寸需独立资格。

冻结整机VM重新只读核对：NPU fabric221.5DRM/549APM，runtime frontend102DRM/7APM，Compute515APM；父子层级不能相加。原操作数→APM几何P95=958及失败Route证明旧系统互连/宏分布不收敛，但未导出独立阻塞网因果。新模块并非Compute直接替换，不能从上述模块差值给出整机PPA。

下一图级适配必须补真实Concat源地址、6Add/3Pool/2Upsample及实际后处理，只读DUT结果；没有新Full74、CPU/sharedAXI/CDC、整机综合、Place、Route或STA资格。正式RTL、CPU/V1/CPU175和全部旧证据不改。完整原始PDS在外部受保护实验根目录，各SYNTHESIS.json含Source/ADF/VM/SNR/FDC/TCL SHA；本目录保留精简摘录与实际RAM端口。
