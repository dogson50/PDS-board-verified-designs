# SoC 裸机固件

这里存放当前 `PC2hdmi_720p60_colorbar` SoC 的 RV32IM 裸机程序。固件不是运行在 Windows 上的应用，而是 CPU 通过 UART 下载后直接从 Boot SRAM 执行的机器码。

目录结构：

```text
software/
├─ app/main.c                 C 应用入口
├─ include/soc.h              当前 SoC 地址映射和 UART MMIO 定义
├─ startup/start.S            复位入口、栈初始化、.bss 清零
├─ linker.ld                  把程序链接到 0x00002000
├─ scripts/build_firmware.ps1 构建 ELF/BIN/LST/MAP
└─ build/                     构建产物目录
```

当前 CPU 复位地址是 `0x00002000`，Boot SRAM 是 `0x00000000–0x0000FFFF`。因此本目录的程序从 `0x2000` 开始链接，单个 `app.bin` 最大约为 `0xE000` 字节；最后 4 KiB 留给栈。

## 工具链

需要支持 `RV32IM`、`ILP32` 的 GNU RISC-V 工具链，至少包含：

```text
riscv-none-elf-gcc.exe、riscv64-unknown-elf-gcc.exe 或 riscv32-unknown-elf-gcc.exe
对应的 objcopy.exe 和 objdump.exe
```

工具链已安装在 `D:\riscv_toolchains\xpack-riscv-none-elf-gcc-15.2.0-1`。构建脚本不要求修改系统 PATH，直接设置：

```powershell
$env:RISCV_TOOLCHAIN_BIN = "D:\riscv_toolchains\xpack-riscv-none-elf-gcc-15.2.0-1\bin"
```

也可以直接传路径：

```powershell
powershell -ExecutionPolicy Bypass -File software/scripts/build_firmware.ps1 `
    -ToolchainBin "C:\path\to\riscv\bin"
```

构建成功后会生成：

```text
software/build/app.elf   调试和符号文件
software/build/app.bin   UART 下载使用的原始机器码
software/build/app.map   链接地址和空间占用
software/build/app.lst   反汇编
```

## UART 下载

将 FPGA 配置完成并连接板卡 UART 后执行：

```powershell
python tools/uart_download.py COMx software/build/app.bin `
    --address 0x2000 --monitor-seconds 10
```

下载工具会自动完成 BREAK、PING、HALT、WRITE 和 RUN。RUN ACK 返回后，CPU 从 `0x2000` 执行 `start.S`，再进入 `main()`，UART 应输出启动信息和 heartbeat。

当前最小程序只轮询 UART TX 状态，不依赖 C 运行库、DDR、定时器或外部中断，适合第一次上板确认 CPU、Boot SRAM、D AXI、UART 和下载链路。
