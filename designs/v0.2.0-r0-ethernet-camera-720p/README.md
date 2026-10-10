# v0.2.0 R0 Ethernet camera to HDMI

**中文说明：** [README_CN.md](README_CN.md)

This is the accepted B044 delivery package for the PGL200Pro / PG2L200H
board. It receives 1280x720 RGB565 camera frames from the PC over Ethernet,
writes them through W0 and DDR, displays them on HDMI, and mirrors the
accepted R0 stream back to the PC.

## Frozen hardware

- Firmware ID: `0928B044`
- Top module: `ethernet_video_hdmi_top`
- Bitstream: `artifacts/build/ethernet_video_hdmi_top.sbit`
- SHA256: `459a98e9f89b7e4ba9f0db7d75cf094521b1000edd25238bed3a82c4f5ba4540`
- Programming record: `artifacts/evidence/programming.json` (`Done=1`)
- Device link: PC `169.254.82.148` to board `169.254.82.2`

The PDS project input, frozen RTL/IP source snapshot, constraints, timing
audits and build provenance are under `project/` and `artifacts/`.

## One-command demo

From this version directory on Windows:

```powershell
& C:\Users\xj235\miniconda3\python.exe -u tools\run_camera_fpga_live_quality.py
```

The script opens the camera once, disables DirectShow automatic exposure,
calibrates and locks exposure for the current scene, uses gain `0`, applies a
small spatial filter, sends with the validated native Winsock v2 sender at a
20-us packet-start period, and opens the `FPGA HDMI mirror` window. The same
accepted R0 stream drives the physical HDMI output.

The receiver uses a bounded preallocated frame assembler. It retains status
and two startup diagnostic images, never writes one file per video frame, and
stops with Esc, `q`, or Ctrl-C.

For a darker scene, set `--exposure -7`. To compare the transport without the
spatial filter, use `--denoise none`.

## Acceptance record

The long native-camera controls used the same frozen B044 bit and validated
20-us native sender:

| Window | Complete fresh frames | Fresh rate | Loss | Pixel mismatch |
|---|---:|---:|---:|---:|
| 60.012 s | 1744/1800 | 29.0609 fps | 0.933/s | 0 |
| 30.000 s repeat | 857/900 | 28.5667 fps | 1.433/s | 0 |

The source and return evidence is retained in
`artifacts/evidence/native_camera_60s.json` and
`artifacts/evidence/native_camera_30s_repeat.json`. The reset recovery control
is `artifacts/evidence/reset_10fps_control.json`.

This tag records the practical user-accepted delivery target: live PC and
physical HDMI camera display with bounded queues and approximately one to two
lost frames per second. It does not redefine the separate strict zero-FCS,
PVT and external HDMI-capture gates.
