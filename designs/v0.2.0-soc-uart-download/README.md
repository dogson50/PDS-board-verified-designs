# v0.2.0 - RISC-V SoC with UART firmware download

This version adds a board-verified RISC-V SoC demo to the Logos2
PG2L200H-6FBB676 DDR-to-HDMI design. The existing DDR/video path remains in
the top-level design; the CPU subsystem uses Boot SRAM for startup and the
existing `DMA4DDR_ctrl_v1` AXIS channels for later DDR traffic.

## Main changes

- RV32IM CPU subsystem with instruction and data caches.
- 64 KiB Boot SRAM, with firmware linked at `0x00002000`.
- UART firmware download over the board UART at 921600 8N1.
- Normal application UART MMIO at `0x1000_0000`: TXDATA `+0x000`,
  STATUS `+0x004`, and RXDATA `+0x008`.
- A single CPU D AXI one-to-two router selects storage or MMIO and holds the
  selected target until the complete B/R response is accepted.
- CPU I/D memory traffic is converted to the existing R3/R2/W1 AXIS paths;
  `DMA4DDR_ctrl_v1` remains the physical DDR AXI master.

The UART download path and normal application UART share the physical UART
pins through a TX arbiter. Loader writes are acknowledged only after the
Boot SRAM AXI write response completes, so a full firmware image can be
downloaded without dropping alternating bytes.

## Contents

- `project/source/`: RTL, CPU, SoC, UART, DDR and board top-level sources.
- `project/ipcore/`: PDS-generated IP inputs used by the board build.
- `project/PC2hdmi_720p60_colorbar.pds` and constraints: PDS project inputs.
- `project/software/`: linker script, startup code, C application and build
  script.
- `simulation/`: focused AXI-router, CPU-DDR AXIS and UART simulations.
- `artifacts/`: final bitstream, timing report, firmware and hardware UART
  evidence.

## Verification

The following checks passed before this version was archived:

```text
soc_interconnect ModelSim: PASS
soc_interconnect PDS compile: PASS
CPU-DDR AXIS integration ModelSim: PASS
CPU-DDR PDS compile: PASS
UART loader and AXI adapter ModelSim: PASS
```

The final bitstream was programmed to the board. On COM5, one UART session
completed BREAK+PING, HALT, a 557-byte write to `0x00002000`, and RUN; the CPU
printed its startup banner and reset vector and produced 30 strictly
increasing heartbeat values during an 8-second monitor window. The device
reported `Done bit = 1`.

Bitstream SHA-256:

```text
26A453AF3DE2429EBBCFDDB6D364870724AD8EDD4C580C1D2B6B92B1203C2BE1
```

Post-route timing reported all constrained endpoints met. Worst setup WNS was
`+0.176 ns` and worst hold WHS was `+0.049 ns`.

This version verifies CPU startup, Boot SRAM, UART download, normal UART
routing and CPU-D AXI/AXIS integration. LED outputs are still top-level
DDR/video status signals rather than CPU MMIO registers, and no NPU is included
in this version.
