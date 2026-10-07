# RISC-V 工具链记录

本工程使用 xPack GNU RISC-V Embedded GCC 15.2.0-1 Windows x64 预编译工具链。工具链没有复制到工程目录，安装位置为：

```text
D:\riscv_toolchains\xpack-riscv-none-elf-gcc-15.2.0-1
```

压缩包保存在：

```text
D:\riscv_toolchains\downloads\xpack-riscv-none-elf-gcc-15.2.0-1-win32-x64.zip
```

SHA-256：

```text
85EF714DACD273B1DADF4AF4892774520AC01915BFA6DA816A56E7E41591E09E
```

本工程构建脚本使用的工具目录：

```powershell
$env:RISCV_TOOLCHAIN_BIN = "D:\riscv_toolchains\xpack-riscv-none-elf-gcc-15.2.0-1\bin"
powershell -ExecutionPolicy Bypass -File software/scripts/build_firmware.ps1
```

xPack 的编译器命名为 `riscv-none-elf-gcc.exe`，并提供 `rv32im/ilp32` multilib；构建脚本已经兼容该命名和目录结构。
