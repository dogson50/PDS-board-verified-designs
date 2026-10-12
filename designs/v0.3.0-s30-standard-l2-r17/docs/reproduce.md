# 打开工程与使用归档

## 校验与工程迁移

在本版本目录运行：

```powershell
python tools/verify_release.py
python tools/prepare_project.py E:/PDS_work/R17
```

目标目录必须不存在，以避免覆盖已有工作。迁移脚本校验原始393项输入，复制工程，只更改top中的一个BOOT_INIT_FILE路径及两份Tcl里的工作目录；生成RELOCATION.json。镜像内容和逻辑未改。原归档及原bit保持不变。

用PDS 2025.2 build 211867打开 `E:/PDS_work/R17/S30_L2_R17_COMBINED.pds`，器件PG2L200H-6FBB676，top为colorbar2hdmi_ddr_test。相对路径输入位于snapshot，约束main200.fdc和sd_placement.fdc。PDS本机安装位置可自行不同。

PDS工程中保留实际设置。按综合→布局→布线→route optimize→timing→bit顺序运行；线程16，normal，seed4。`run_synth.tcl`保存原始综合输入命令，`run_physical_normal.tcl`保存P&R命令。后者需要工程已有综合结果。当前工具不支持此配置的performance模式。

**迁移副本只做了路径校验，没有重新综合/上板；其新产物必须独立检查。** 要使用本次已验证结果，直接下载归档bit，并校验SHA256。

## 上板

1. 连接JTAG、UART并供电，在PDS Programmer扫描到PG2L200H。
2. 选择 `bitstream/R17_soc200_verified.sbit`，执行易失FPGA配置。本次没有Flash固化记录。
3. 串口921600、8N1，无流控；本机记录为COM7，其他电脑按实际端口。
4. SD根目录存在有效APP.XBI时，可见SD_AUTO_TRY、SD_BOOT_OK及应用日志。归档测试镜像在 `evidence/board_r1/firmware/APP.XBI`。若卡上没有文件，使用读卡器复制，不要求格式化。

UART软件加载器已经运行并停留在接收状态时，可使用归档 `ddr_boot.py send <COM端口> <XBI路径>`；若应用已接管串口，先通过硬件加载器恢复boot。原始 `run_suite.py` 展示完整恢复和负向测试流程，但含本机锁模块与路径依赖，属于证据，不是开箱即用的跨机器脚本。不要同时运行多个板卡下载器。

Boot镜像位于project/snapshot/source/soc/boot_image.memh；本次硬件加载器恢复的boot_exact.bin与其0x2000–0xffff内容一致。SD DMA无需写卡，基准程序会改写其明确的DDR测试缓冲区。

## 仿真复查

`evidence/sim_*`保存本次testbench、PASS日志、脚本及必要输入；不提交可再生仿真work目录或vvp。原始脚本含本机Icarus/ModelSim和源码绝对路径；重跑时在独立工作区调整工具路径，并将源码指向迁移工程的snapshot。`sim_units/run.py`对应六个L2用例；`sim_cwc`是CPU+缓存+UART+DDR模型集成用例。历史SD接收独立用例的结果记录在SIM_RESULTS_R17.json，不能由重新运行六个L2用例代替全部11组。

历史报告和脚本原样保留，报告内链接路径按原R17目录记录；发布版优先使用README和本目录导航。`SHA256SUMS.json`按发布布局重新绑定全部文件。
