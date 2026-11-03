# UART 程序下载与普通 UART 共存

当前 SoC 使用 125 MHz 时钟下的 921600、8-N-1 UART。程序下载和应用 UART 共用同一组 RX/TX 引脚，但通过入口检测、接收屏蔽和发送仲裁隔离两种业务：

```text
uart_rxd -> RX PHY -> 普通 RX
                   -> BREAK + PING -> 下载器
普通 TX ----------------------------+
下载器 ACK -------------------------> TX 仲裁器 -> TX PHY -> uart_txd
```

没有 BREAK 时，接收到的字节交给应用 UART；收到 BREAK 后，只有 CRC 正确的 PING 才会打开下载会话。下载会话打开后，下载器等待 CPU 总线空闲并暂停 CPU，ACK/NAK 由下载器独占 TX。RUN 的 ACK 发送完成后才释放 CPU 和应用 UART。

## 下载协议

```text
55 AA 5A A5 | CMD | ADDRESS_LE32 | LENGTH_LE32 | PAYLOAD | CRC32_LE
```

CRC 覆盖 `CMD + ADDRESS + LENGTH + PAYLOAD`，算法与 Python `zlib.crc32` 一致。命令为 `WRITE=1`、`RUN=2`、`HALT=3`、`PING=4`；成功返回 `0x79`，失败返回 `0x1f`。单帧 payload 最大 1024 字节。

当前 Boot SRAM 地址范围是 `0x00000000–0x0000ffff`（64 KiB），CPU 复位入口是 `0x00002000`。主机工具默认从 `0x2000` 写入，不能越过 `0x10000`。

```powershell
python tools/uart_download.py auto firmware.bin --chunk 256 --monitor-seconds 5
python tools/uart_terminal.py auto --firmware firmware.bin
python tools/uart_terminal.py auto --attach
```

板级引脚为 `uart_rxd=B24`、`uart_txd=C24`，约束在 `colorbar2hdmi_ddr_test.fdc`。这是当前 Logos2 PG2L200H 板卡的引脚，不能直接套用参考 ZIP 中 Xilinx XC7A 的 N17/P17。

## RTL 模块

- `uart_rx_phy.v`：UART 接收、帧错误和 BREAK 检测。
- `uart_remote_entry.v`：BREAK 后的固定 PING 入口窗口。
- `uart_loader.v`：帧解析、CRC、暂存 RAM、CPU 停止/运行控制。
- `axi32_loader_write_adapter.v`：把下载器的单字节提交转换成单拍 32 位 AXI 写，接入现有 D AXI→`Dmemory_subsystem`→Boot SRAM/DDR 路径；下载器在适配器忙时保持提交不丢失。
- `uart_tx_arbiter.v`、`uart_tx_phy.v`：应用 TX 与下载 ACK 的仲裁和 8-N-1 发送。
- `soc_uart_axi.v`：CPU D AXI 的 UART 控制寄存器，基址 `0x10000000`；`+0` 为 TXDATA，`+4` 为 STATUS，`+8` 为 RXDATA。

下载写 Boot SRAM 时不增加额外 RAM 写端口，Boot SRAM 仍保持 I 读、D 读写的单写口结构。CRC 错误、越界或 AXI 写失败不会被当作正常程序提交。
