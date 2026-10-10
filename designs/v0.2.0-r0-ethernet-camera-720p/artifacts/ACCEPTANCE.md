# B044 acceptance summary

| Item | Result | Evidence |
|---|---|---|
| Bit/source/hash binding | PASS | `build/BUILD_INPUTS.json`, `build/MANIFEST_SHA256.txt` |
| Programming and Done | PASS | `evidence/programming.json` |
| Firmware identity | PASS | `evidence/native_camera_60s.json` UART binding |
| 60-second practical camera transport | PASS | `evidence/native_camera_60s.json` |
| 30-second repeat | PASS | `evidence/native_camera_30s_repeat.json` |
| Exact returned RGB565 pixels | PASS | both native camera records, mismatch 0 |
| PC mirror and physical HDMI observation | PASS for user acceptance session | live quality demo record in source workspace |
| Strict zero-error transport | Separate open engineering gate | RFCS/PCER/FILT are retained in UART evidence |

The submitted hardware artifact is the frozen B044 bitstream. The camera
quality changes are PC-side only and do not alter the bitstream hash.
