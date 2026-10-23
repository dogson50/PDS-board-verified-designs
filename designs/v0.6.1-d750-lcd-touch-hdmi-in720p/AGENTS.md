# v0.6.1 发布目录规则

- 本目录只对应 `v0.6.1-d750-lcd-touch-hdmi-in720p`，不要混入 1080p、以太网或 R0 候选的 bit 和日志。
- 修改 RTL、约束、Boot 镜像或 PDS 输入后，必须重新综合、布局布线、生成 bit，并重新核对 12 组时序报告。
- `project/snapshot/source` 是本版本冻结源码；运行期间不要覆盖它，也不要把 `prj_tasks/`、仿真工作目录或个人临时文件提交进发布目录。
- 下载只允许 FPGA SRAM、CPU Boot SRAM 和 CPU 私有 DDR；禁止写启动 Flash/SD。
- 板卡测试使用共享 board guard/lease，COM7/921600，DTR/RTS=false。板卡忙时等待，不终止其他任务，不绕过锁。
- 远程下载必须核对 pinned SSH host key、bit 本地/远端 SHA256、PDS 返回码和 `The done bit is 1`。
- UART identity protocol 在本版本 manifest 中声明为 `none`；不能把缺少 IDEN 直接判为 JTAG 失败。
- `functional_acceptance` 只在物理 HDMI 显示器确认画面后才可置 true；`production_release_accepted` 需要维护者单独审核。
