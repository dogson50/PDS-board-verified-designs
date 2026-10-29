# C10 模型装载与软件执行

## 已取得的证据

- **动态双输入CPU/FreeRTOS Full74通过**：同一固件/模拟器，原图512.188秒、零图493.125秒；各74算子/63卷积完成，原图全量数值Golden及CPU实际4条检测/24word一致，零图0候选/0检测，实际结果发生变化。硬件5335906/5335743周期，DDR AW/B/AR=18428/18428/43502与18428/18428/43500。零图仅输入响应/协议资格，无独立数值Golden。全部SHA/原日志及适用边界见`DYNAMIC_SUITE.json`，仍是SIM_ONLY预加载，不是完整SD/板载或物理时钟STA。
- **真实512B权重→CPU CRC→实际op0通过**：394.406秒，13条SD命令/1扇区/1次W2 DMA，目标DDR-local0x14000000启动前毒化；CPU从uncached0x94000000读取512字节校验后才启动C10，NPU实际AXI读该权重区，1638400个op0输出全量Golden通过。模型其余输入/Bias/权重仍SIM_ONLY预加载，裸机单算子、CPU/UI170/NPU100，不是FatFs/FreeRTOS全模型装载或实板。`SD_WEIGHT_SUITE.json`三项同可执行文件/同固件完整PASS。
- **新增两项真实负向验证**：BRESP 399.032秒，CPU识别DMA错误，AW/B=1/1、CPU读回0、NPU启动0；DDR第17字节在B完成后破坏，399.688秒，CPU实际读取512字节并因CRC错误拒绝，NPU启动0。均exit0且具有各自预期错误标记；不是把超时或异常当作PASS。原始日志与全部输入/可执行文件SHA同目录可核对。
- 首次Verilator编译因多级defparam不支持，改用隔离INIT_PRECLOCKS=80默认参数；首次CPU执行因旧仿真decoder/adapter拒绝byte而Trap。两次失败均保留，最终仅绑定已在正式综合和原SD测试使用的byte-read模块，生产RTL/地址/Trap未修改。实际源码/ELF/输入/日志SHA及复现命令保留在SD_WEIGHT_PREPARED/COMPILE与外部RESULT中。
- 74×22描述符逐字匹配正式C10 graph；模型为YOLOv8n、Ultralytics8.0.196。源文件、量化、每层权重/Bias及DDR生产者/消费者见 `DATA_CONTRACT.json`。
- 打包 `MODEL.BIN` 72,378,368字节：rawcamera/权重/Bias有效记录5,930,704字节，必需零洞66,447,664字节真实初始化。SHA256 `f3b54a80a6f1c29405c601aca384d027f5a8ad1470eed93a30f50200fbbaf145`、CRC32 `ecb31740`。输出文件在外部 `deployment_r1/sd_model_only/C10`，不是已写入SD卡或DDR的证明。
- FEATURE/RGB为RTL预处理输出，正式装载不再读取这两份参考。DDR模型在启动前毒化输出区，Full74逐字节验证实际生成；参考值不进入DUT可读DDR。MODEL地址0x02800000→CPU uncached 0x92800000→DDR-local 0x12800000，长度经现有地址检查器验证；结束0x96d06800，避开0x98000000开始的共享cached别名。文件包不分配实际FatFs LBA。
- 构建脚本改为编译当前npu_service/graph74，不再引用r16旧服务；冻结storage/UI源码不变，在构建目录生成装载回调。FatFs仅由storage任务访问，NPU任务等待全部CRC就绪，失败不提交。
- 正式SD装载版ELF/App/Boot bundle及INFERENCE_RUN仿真版均交叉构建PASS，链接空间与准确镜像SHA见 `FIRMWARE_BUILDS.json`。代码位于0x84300000的256KiB保留区，workspace与初始栈分离，无需扩大Boot SRAM或共享DDR窗口。
- 第一份新服务固件独立SIM_ONLY Full74：74/63/4、4,371,456,000 products、硬件5,336,941周期、DDR AW/B/AR=18440/18440/43533，533.781秒。具体适用源码/ELF/App哈希见 `GOLDEN_SIM_RESULT.json`。后续MODEL-only/Inference源码有独立构建身份，不能直接继承该镜像的运行资格。
- Loader新增缺文件、短读、后端错误、超时、CRC、越界/溢出等测试；服务新增Golden/非Golden结果、CRC阻止启动、硬件错误、超时及one-shot拒绝测试。`LOADER_UNIT.json`/`SERVICE_UNIT.json`均仅HOST_UNIT，假后端不是SD/RTL推理证明。

## 尚缺什么

完整FatFs→真实SD控制器→共享DMA→72MB DDR payload→C10执行尚未联合通过；既有512B raw-LBA CPU/SD/DDR模型PASS保持独立。SIM_ONLY装载不代表板级模型部署。

INFERENCE_RUN读取真实后处理数量、坐标、类别、置信度与anchor，和固定四组Golden比较明确分离。当前endpoint的started只能经reset清除，API明确one-shot；尚不能连续摄像头推理。两种实际输入已通过，采用两次独立reset，不能当作同一实例连续帧资格。分段装载及rearm隔离验证将另存证据。

物理参照仍为CPU125/NPU50、DRM392.5、Place297.40%的fanout128。唯一串行retirement虽整机减少27579 FF、线长降12.231%，但Place最坏316.14%、超限93/27，REJECT、不Route，详见相邻`C10_SERIAL_RETIRE_20261029/SUMMARY_CN.md`。模型执行仿真使用CPU/UI170、NPU100，不是该物理频率的STA证据。Route、STA、bitstream、BOARD均未通过。

## 复现入口

```powershell
py tools/audit_c10_deployment.py --package-dir <新的隔离输出目录>
py tools/run_c10_deployment_sim.py --firmware <显式SIM_ONLY的GOLDEN_TEST构建> --label <新标签>
```

```bash
C10_FIRMWARE_OUT=<新目录> C10_RUN_MODE=GOLDEN_TEST C10_SIM_ONLY_PRELOADED=0 bash tests/c10_payload_host/build_firmware_wsl.sh
C10_PAYLOAD_TEST_OUT=<新目录> bash tests/c10_payload_host/run.sh
python3 tests/c10_payload_host/run_modes.py <新目录>
```

全部大文件、固件镜像及原始日志保留在外部 `A:/PDS-D750-p125-c10-integration-20261028/experiments/deployment_r1`。本目录保存可复核输入/输出SHA、构建合同和精炼结果，不修改冻结V1/CPU175/原始Golden，不Push、不占板。
