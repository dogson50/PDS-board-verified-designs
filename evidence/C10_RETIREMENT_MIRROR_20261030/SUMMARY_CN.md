# Retirement 覆盖与正式 Mirror 消费链

最新：**保持同源、仅使用Verilator信号可见性控制后，正式mirror链功能/端口/停顿计数与ModelSim一致。Folding仍无Full74/整机综合/Place资格。** 原默认配置和-O0失败保留，下表记录其原始结果。

32包最小复现不含物理RAM/CPU/DDR，默认Verilator在110ns首包canonical写束即失败，ModelSim通过；相同源码加`--public-flat-rw`后Verilator通过。正式完整链同样仅增加该选项，编译47.047秒、运行2.219秒，204800输出和204800包通过，全部数据/协议/Bank断言保持。功能/端口/重叠/hold/check/stall/释放计数逐项一致；两个阻塞场景的首阻塞观察时间戳差1拍，显式保留，不宣称绝对时间或周期等价。详见VISIBILITY_CONTROL.json。

这个对照支持隔离测试上下文的Verilator依赖优化问题，不证明正式RTL需要改动，也不替代旧Full74失败。下一步只允许一次有因果触发、200秒预算的完整系统前缀：合法DDR WREADY有限阻塞，实际双槽mirror及retirement饱和、生产者真正等待后释放；最多50000 UI周期，否则首错信号fatal。前缀覆盖不成立就不启动Full74，更不综合/Place。

| 新测试 | ModelSim | Verilator | 范围 |
| --- | --- | --- | --- |
| 原生产 retirement、paired pool、原 Bank monitor，4场景 | PASS，4.609秒 | PASS，0.969秒 | 204800输出；自由消费 overlap=0，有限背压 overlap=31；数据/物理端口/稳定性/非法mask/reset |
| 加正式 H160/W160/G2 mirror 及正式 mirror pool | PASS，6.047秒 | FAIL，0.329秒 | ModelSim核对204800输出与204800包，有限背压 overlap=32 |
| 同一源码，Verilator `-O0` 对照 | 不适用 | FAIL，0.313秒 | 首像素相同失败 |

固定生产间隔144/288只是受控激励，不能当完整Compute实际节奏。独立测试曾在同一negedge读取monitor自增计数，跨工具相差1；仅延后1ns取快照后四场景计数完全一致。编译声明、错误复位观察顺序及计数竞态的早期失败源码/日志全部保留。

正式链首次使用posedge记分，改为negedge+2ns稳定采样后仍同样失败。因此不能把差异解释成单纯首像素采样过早；原生产RTL、激励、数据断言和物理Bank monitor均未改。

## 首个差异

只读C++ harness重新链接已有失败模型，不重编译RTL、不驱动信号，链接约1–2秒、观察0.109–0.125秒。它在已知fatal前停止，进程成功仅表示观察完成，绝不是测试PASS。

- 3010ns：输入quant/activation低64bit为`4d42372c21160b00`，低半写使能有效，但canonical `wd0`全0；3030ns下一输入同样失配。
- 3650ns：首个`m_valid=1`、tag正确、retirement及池读使能有效，但读出和像素仍0。差异已发生在写RAM前。
- 保留生成C++中canonical `wd[0]`赋值仅位于settle函数的证据及全部生成源SHA。`-O0`也不解决，尚未最终区分编译依赖/敏感性、测试上下文或RTL表达方式问题，不擅自改正式编码器。

ModelSim证明实际双槽mirror背压能传回retirement；它不能证明此前整系统DDR等待实际阻塞该消费端，更不能证明原基线全部region1 overlap均来自prefix。原Full74与加强反压补测FAIL原样保留，新局部结果不替代其资格。

## 决策

不追加Full74/PDS/Place/Route。下一步先将“动态canonical输入、静态写束”提取为最小跨工具复现；解释/隔离差异后才考虑完整系统消费端背压激励，不扫描DDR等待比例，不放宽覆盖要求。

入口为`tools/run_c10_retirement_cadence.py`与`tools/run_c10_retirement_mirror.py`。源码/ROM SHA、工具版本、精确命令、失败前源码和外部生成C++索引见两目录RESULT.json。已结束目录禁止覆盖。只读harness的`observe`阶段依赖失败模型`.a/.o`，全部保留。清理只涉及已结束的独立cadence两套对象，68文件/281607107字节，见`../EXPERIMENT_CLEANUP_REPORT_20261030_RETIREMENT.json`。

本阶段未测得任何资源或物理改善。较优完整SoC参照仍CPU125/NPU50：LUT102318、FF100719、LUTRAM9521、DRM392.5、APM569；Place297.40%、超100/200窗口82/21。旧Route40分钟中止在28898未布线/81734过用，非最终Route PASS/FAIL。无新STA、bitstream或BOARD资格。
