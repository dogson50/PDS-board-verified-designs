# 第三方与分发边界

此为本地比赛评审材料，不是公开开源发行。以下按已有原始许可记录归类；缺少模型授权不能用“研究用途”代替许可。源码包附可找到的原始许可，不重新给第三方代码授予权限。

| 组件 | 现有依据 | 处理 |
| --- | --- | --- |
| RISC-V / biRISC-V基础CPU | 仓库LICENSE为ultraembedded BSD-style；部分biRISC-V源文件头另有Apache-2.0标记 | 原LICENSE、源文件头及Apache-2.0原文随包；逐文件保留版权，不将全部CPU统一称BSD |
| DDR multichannel DMA | CERN-OHL-P-2.0，Xiao Jun，仓库NOTICE/完整LICENSE | 原文随包；其NOTICE明确uiFDMA不是Covered Source |
| P125 NPU研究输入 | `third_party/p125-npu/NOTICE.md` | 没有对周围vendor/upstream依赖授予许可证；只用于已授权团队/评审范围，不称全部MIT/开源 |
| Pango DDR/PLL/RAM/APM及加密IP | PDS生成文件及Pango工具许可 | 本地构建输入保留；不包含PDS安装程序或声称获得公开再分发权 |
| COCO80量化权重 | 冻结 `weights.bin`及PACKAGE对应的既有MODEL.BIN/Graph74 | checkpoint训练来源与权重再分发许可未完整签核；保留来源链和SHA，不假定COCO数据许可等于权重许可 |
| OpenCV主机采集 | 现场已安装opencv-python，具体版本/许可依现场环境 | 仅采集/格式转换；软件环境不随包复制，也未运行YuNet |
| Python / pyserial | 现场Python3.12及pyserial | 运行依赖，不打包解释器或修改全局环境 |
| CoreMark | `third_party/pango-riscv-cpu/third_party/coremark/LICENSE.md` | 仅历史/官方指标说明；本次演示固件不等于CoreMark程序 |
| FreeRTOS | 既有MIT原文 | 当前RAM演示为专用固件，不将历史RTOS资格嫁接；重点目录存档中若出现内核则保留原文 |

模型本轮不更换、无Face迁移。权重许可与未完整签核的vendor/IP是发布范围限制，不通过改名或删除NOTICE掩盖；公开分发前由权利人补齐授权。本地材料可以先交付给用户审阅，不能把本说明作为自动公开上传的许可。
