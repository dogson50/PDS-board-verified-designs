# B044 live camera demo

Run this from the project root:

```powershell
& C:\Users\xj235\miniconda3\python.exe -u tools\run_camera_fpga_live_quality.py
```

The script opens the camera once, disables DirectShow automatic exposure,
calibrates and locks exposure for the current scene, applies a small spatial
filter, starts the validated native v2 sender at the 20-us packet period, and
opens the visible `FPGA HDMI mirror` window. The same accepted R0 stream drives
the board HDMI output.

Only bounded status data and two startup diagnostic images are retained. It
does not save every video frame. Press Esc or `q` in the mirror window, or
Ctrl-C in the terminal, to stop both processes.

Useful adjustments:

```powershell
# darker scene or a camera that needs manual tuning
& C:\Users\xj235\miniconda3\python.exe -u tools\run_camera_fpga_live_quality.py --exposure -7

# inspect transport without filtering
& C:\Users\xj235\miniconda3\python.exe -u tools\run_camera_fpga_live_quality.py --denoise none --duration 60
```
