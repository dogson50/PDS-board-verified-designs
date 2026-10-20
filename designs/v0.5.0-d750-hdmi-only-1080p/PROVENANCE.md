# D7500003 HDMI-only source provenance

The active clean top is `source/hdmi_in2out_top.sv`:

```text
HDMI receiver RGB888 -> W0 -> DDR3 -> R0 -> HDMI readout -> HDMI transmitter
```

The upstream SoC reference is
[dogson50/PDS-board-verified-designs, d750-release, v0.4.0-d750-d715-cpu170](https://github.com/dogson50/PDS-board-verified-designs/tree/d750-release/designs/v0.4.0-d750-d715-cpu170).
The local D750 snapshot and its SOURCE_HASHES.json identify the reference files;
no unverified Git commit is claimed. CPU170, DDR IP, cache, AXI, UART and SD
remain with ENABLE_NPU=0. Unused NPU definitions remain in the reference
compile list but are not elaborated in this configuration.

HDMI bus/pin and MS72xx integration follows the board's
4_10_HDMI_IN_DDR3_HDMI_OUT reference. The input adapter produces the W0
frame-marked 32-bit RGB stream in the receiver clock domain.

Five changes from the D750 reference predate this Ethernet removal and are
preserved from the camera-displaying D7500002 candidate:

- hdmi_readout.sv: 1920x1080 timing, 2200x1125 totals at 60 Hz.
- ipcore/pll/pll.v: 148.5 MHz output pixel clock.
- ms72xx_ctl.v: clock and enable receiver initialization, then initialize the transmitter.
- ms7200_ctl.v: RGB 1080p60-only EDID instead of the original 4K-capable monitor table.
- ddr/WFIFO_VIDEO.v: synchronize FIFO-empty and controller-idle status into the HDMI input clock domain.

D7500002 comparison bit SHA256:
`d3013a591373503479c93c6c18e7787885b5e1efb1d404184e499d7b8dfb5b61`.
Its observed camera display is historical evidence, not validation of D7500003.

Changes in D7500003:

- Remove the R0 fork, mirror FIFO, packetizer, RGMII serializer and MDIO engine.
- Connect DMA R0 data, valid, user, last and ready directly to hdmi_readout.
- Exclude Ethernet RX/TX sources and Ethernet-specific IP from the compile list and release.
- Remove PHY RX ports. Retain output pins solely for inactive levels; MDIO is high impedance.
- Relocate the shared async_fifo_gray to source/cdc/; logic is unchanged and required by AXI CDC.
- Use identity D7500003 and top hdmi_in2out_top; no UART IDEN protocol is implemented.
- Make project and Boot SRAM paths relative to the standalone build directory.

The archive/export evidence/source_review.json compares nine HDMI path modules
against D7500002, the shared FIFO logic and direct R0 handshakes. Of the selected
reference snapshot files, 232 match the D750 reference byte-for-byte; the five
differences are listed above. Exact frozen build inputs are hashed in the export's
SOURCE_HASHES.json and the archive's evidence/inputs_before.json.

Build, timing and hardware observations are separate statuses in
evidence/BUILD_SUMMARY.json. Existing copyright and license notices are retained;
Pango IP and third-party CPU sources retain their original terms.
