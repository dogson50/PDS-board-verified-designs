# 工程打开、迁移与复现

## 校验与工作副本

```powershell
python tools/verify_release.py
python tools/prepare_project.py D:/PDS_work/C09_NPU0
```

目标目录必须不存在。脚本先验证冻结文件，再复制`project/`，修改工作副本顶层BOOT_INIT_FILE路径及Tcl/PDS里的原始构建根路径，并移除原GUI项目对未交付的generated device-map PCF的单条引用（原PCF保存在evidence/timing，新的device-map会重新生成；main200.fdc和sd_placement.fdc保持字节相同），输出RELOCATION.json和被修改文件的前后hash。不修改本归档RTL。Boot镜像字节必须不变；不在GUI工作副本生成prj_tasks之前自动继承原bit的资格。

PDS 2025.2打开工作副本`C09_NPU0_SOC.pds`（不是历史默认器件的临时run工程）。顶层colorbar2hdmi_ddr_test，器件PG2L200H -6 FBB676。工作副本为可写；原始PDS保留构建状态，但prj_tasks未交付，旧结果节点不代表你已完成新综合。

## 重建

在PDS Tcl环境source工作副本`run_all.tcl`：重新创建工程、compile、ADS综合、normal seed1布局布线、完整时序报告、生成bit；脚本使用16线程。也可依次`run_synth.tcl`与`run_pnr.tcl`。路径带空格时在Tcl用花括号。

NPU=0使用main200.fdc；NPU=1必须使用独立`run_synth_npu1.tcl`和main200_npu1.fdc（g_npu/u_npu_pll的50MHz generated clock），不能只改顶层1继续套关闭分支约束。开启脚本会生成npu1_build目录中的独立工程；其新结果必须自行完成完整功能/时序/上板验证。

## 已验证bit与启动

合格文件`bitstream/C09_NPU0_soc200_verified.sbit`，SHA256以SHA256SUMS.json及evidence/BOARD_RESULT.json为准。JTAG扫描器件PG2L200H后下载到易失配置；本次实测未写Flash。硬件供电/接线按原板配置，UART 921600波特（原机器COM7）。独占串口/JTAG，避免其他会话切换配置。

原Boot会尝试从SD根目录APP.XBI自动启动DDR应用；没有同样SD内容时不要把等待/缺文件理解成硬件失效。UART软件工具及实测镜像位于evidence/board_r1；XSBI/XBU1有独立于硬件Boot BRAM加载器的镜像协议，按对应工具操作，不能把ELF直接作为原始BIN发送。

CoreMark四套ELF/原始BIN和DDR COREMARK.XBI在evidence/coremark_long；真实采集器源、原始命令和输入清单保留，按[长测说明](coremark.md)重放。原程序在计时窗口外打印，无主机时间估分。

迁移后的源文件路径不同不等于逻辑改变；重新综合/布局布线产生的bit仍需新的hash、完整时序及上板验收，不能借用此处已测bit的成绩。
