# HDMI + accepted-R0 return candidate 0928B044

Bit SHA256: `459a98e9f89b7e4ba9f0db7d75cf094521b1000edd25238bed3a82c4f5ba4540`.

Scope: PC RGMII RX -> W0 -> DDR -> accepted R0 -> HDMI + FIFO/125MHz TX -> PC; no DVP, no R1 and no extra DDR reader.

The pre/post source and constraint hashes were independently compared to the current files before archiving. PDS rewrites its project descriptor during the build; the original input descriptor is retained as BUILD_INPUT_PROJECT.pds alongside its recorded hash.

Static timing audit: 40 input paths, correct edges=True, minimum reported RX input slack=0.177 ns.

Hardware and dynamic video acceptance are intentionally pending. Do not treat this archive as a production release until the exact firmware ID, programming hash, fresh-frame transport, FCS, pixel and long-run tests pass.
