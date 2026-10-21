# D750 NPU=1 鏁村悎鍊欓€夋敹灏炬姤鍛婏紙2026-10-22锛?
## 缁撹

鍦ㄥ厑璁告暣鍚堢増闄嶉鐨勫墠鎻愪笅锛屽綋鍓嶅喕缁撳€欓€変负 `npu125_strict_seed3`銆傚畠浣跨敤鐪熷疄 `cpu125_pll`锛圕PU/SoC 125 MHz锛夈€丯PU 50 MHz銆丏DR/鍙傝€冩椂閽?125 MHz 鍏崇郴锛屽畬鎴愪簡 PDS 缁煎悎銆佸竷灞€甯冪嚎銆丼low/Fast 澶氳 STA 鍜?bitstream 鐢熸垚銆?
杩欐槸涓€鐗堝彲澶嶇幇鐨勬暣鍚堝€欓€夛紝涓嶆槸宸茬粡瀹屾垚鏁存満涓婃澘楠屾敹鐨勭増鏈€?75 MHz D750 CPU-only 瀹炴澘鎴愭灉浠嶄繚鐣欏湪鍘熷垎鏀?褰掓。涓紱NPU銆丅044 瑙嗛銆丠DMI銆丩CD/GT911 缁勫悎鍚庤祫婧愬拰甯冪嚎鎴愪负涓昏鐡堕锛屽洜姝や笉鑳芥妸 CPU-only 鐨?175 MHz 棰戠巼鐩存帴濂楀埌鏈暣鍚堥《灞傘€?
## PDS 涓?bitstream 璇佹嵁

鍊欓€夊伐绋嬶細`experiments/npu125_strict_seed3/D750_LCD_TOUCH_NPU125_STRICT_SEED3.pds`銆?
瀹屾暣澶氳鎶ュ憡 `evidence/pds_npu125_strict_seed3/d750_b044_lcd_touch_integration.rtr` 鐨勫叧閿粨鏋滐細

| 鏃堕挓 | 绾︽潫棰戠巼 | PDS 浼扮畻棰戠巼 | 鏈€宸?Setup WNS | 缁撹 |
|---|---:|---:|---:|---|
| `ref_clk` | 125 MHz | 147.6669 MHz | +1.228 ns | 閫氳繃 |
| `soc_clk_125` | 125 MHz | 131.6656 MHz | +0.405 ns | 閫氳繃 |
| `phy0_rxc` | 138.8889 MHz | 211.9093 MHz | +2.481 ns | 閫氳繃 |

鎶ュ憡鐨?`Design Summary : All Constraints Met`锛孲low/Fast Setup銆丠old銆丷ecovery銆丏DR/CDC 绾︽潫鍧囨棤 failing endpoint銆係D generated clock 鎸夊疄闄呮暣鏁板垎棰戣瘑鍒负 `sd_clk_31p25`锛屾病鏈夌户缁娇鐢ㄦ棫鐨?50 MHz 铏氭瀯鏃堕挓妯″瀷銆?
bitstream 宸茬敱鍚屼竴涓?routed ADF 鐢熸垚锛?
- `evidence/pds_npu125_strict_seed3/d750_b044_lcd_touch_integration.sbit`锛?,188,552 瀛楄妭锛汼HA256 `305A095D3EA098E5C8C63AB4CB668B358BDAE67AC1AF2C386A728700D7DE115D`銆?- 鍚岀洰褰曚繚鐣欏尮閰嶇殑 `.smsk`銆乣.bgr`銆丼TA 鎶ュ憡銆佺敓鎴愭棩蹇楀拰 `manifest.sha256`銆?- `manifest.sha256` 鍚屾椂璁板綍 PLL銆丗DC銆佸叧閿?RTL銆丳&R ADF/netlist 涓?bitstream 鐨勫搱甯岋紝閬垮厤涓嶅悓鍊欓€夋贩鐢ㄣ€?
## 鍔熻兘浠跨湡

宸叉湁 ModelSim 璇佹嵁閫氳繃锛?
- CPU+NPU锛歚CPU_NPU_PASS cycles=168208 ... DDR_R=1056 DDR_W=575 ... Errors=0`銆?- NPU endpoint锛歚NPU_ENDPOINT_PASS native_tensor channels=16 ... irq=1`銆?- Shared DMA锛歚SHARED_DMA_PASS checks=161648 commands=38 grants=361 ...`銆?- NPU SoC锛歚NPU_SOC_PASS checks=2176 axi_writes=154 axi_reads=168 ...`銆?- DMA AXI BRAM锛歚DMA_AXI_BRAM_TB PASS pixels=256 bubbles=0 errors=0`銆?
杩欎簺鍥炲綊瑕嗙洊 NPU MMIO銆佸叡浜?DDR銆丏MA銆両RQ銆丆PU mailbox 鍜屽湴鍧€瑙ｇ爜淇锛涘畠浠笉绛夊悓浜?USB 鎽勫儚澶淬€丠DMI 鐗╃悊閾捐矾銆丩CD/瑙︽懜鍜?NPU 骞跺彂瀹炴澘閫氳繃銆?
## 灏氭湭閫氳繃鐨勯獙鏀堕」

褰撳墠浠嶆湭瀹屾垚锛?
1. 鍏变韩鏉垮崱涓婄殑鏄撳け JTAG 涓嬭浇銆佸疄闄?CPU 鏃堕挓娴嬮噺銆丅oot銆丏DR stress 鍜?NPU 浠诲姟銆?2. 鐪熷疄 USB 鎽勫儚澶?+ YuNet 浜鸿劯妫€娴?+ B044 UDP + FPGA HDMI 杈撳嚭绔埌绔祴璇曘€?3. 鐗╃悊 HDMI銆丩CD/GT911 瑙︽懜涓?NPU 骞跺彂绋冲畾鎬у強澶氭澶嶄綅鎭㈠娴嬭瘯銆?4. 125 MHz 鏁村悎鐗?CoreMark 瀹炴祴锛?75 MHz CPU-only 鐨?CoreMark 缁撴灉涓嶈兘澶栨帹鍒?NPU=1 鏁存満銆?
鍥犳鏈€欓€夊彲浠ヤ綔涓轰笅涓€姝ヤ笂鏉块獙璇佺殑姝ｅ紡杈撳叆锛屼絾褰撳墠涓嶈兘绉颁负鈥滄暣鏈哄凡楠岃瘉鈥濇垨鈥?75 MHz 鏁村悎鐗堚€濄€?
## 鍚庣画鎵ц椤哄簭

鍏堢敤鏈姤鍛婂拰鍝堝笇娓呭崟閿佸畾 `npu125_strict_seed3`锛屽彧鍋氭槗澶遍厤缃畬鎴愭澘绾ч獙鏀讹紱鑻ユ澘绾у姛鑳介€氳繃锛屽啀浠ョ湡瀹炴憚鍍忓ご閾捐矾涓轰富绾胯ˉ榻愯棰戞祴璇曘€傞鐜囦紭鍖栨斁鍦ㄦ暣鏈哄姛鑳介棴鐜箣鍚庯細浼樺厛灏濊瘯淇濇寔 NPU=1 鐨?125 MHz 骞舵敼鍠勬嫢濉烇紝鍐嶈瘎浼?130鈥?35 MHz锛?50 MHz 鍙婁互涓婂€欓€夊湪褰撳墠璧勬簮鍗犵敤涓嬩粛涓嶅叿澶囬€氳繃渚濇嵁銆?
## 鏉跨骇棰勬缁撴灉锛?026-10-22锛?
閫氳繃鏃㈡湁鍏变韩閿佹祦绋嬭繛鎺ヨ繙绔?Windows 涓绘満鍚庯紝COM7 琚敮涓€璇嗗埆涓?CP210x 鏉垮崱涓插彛锛孞TAG 鎵弿璇嗗埆 `PG2L200H`銆俙cfg_program` 鏃ュ織璁板綍鎴愬姛锛岄殢鍚庨噸鏂版壂鎻忓緱鍒?`done bit = 1`锛涘€欓€?bitstream 鐨?SHA256 涓庢竻鍗曚竴鑷淬€傛暣涓繃绋嬫湭鍐欏叆 Flash/SD锛屽叡浜攣宸查噴鏀俱€?
鑷姩鍖呰鍣ㄥ湪閰嶇疆鍛戒护瀹屾垚鍚庣瓑寰?`cdt_cfg_shell` 杩涚▼閫€鍑鸿秴鏃讹紝鍥犳娌℃湁鎶婅繖娆¤褰曟垚瀹屾暣 board PASS銆傞厤缃悗 UART 20 绉掓敹鍒?0 瀛楄妭锛屽皻鏈彇寰?Boot銆丏DR 鎴?NPU 杈撳嚭锛汵PU 璁＄畻銆丏DR stress銆丆oreMark銆乁SB 鎽勫儚澶?HDMI 鍜?LCD/瑙︽懜骞跺彂浠嶄负 PENDING銆傚師濮嬭褰曡 `evidence/board_npu125_seed3/BOARD_RESULT.json` 鍜?`BOARD_PREFLIGHT_CN.md`銆?

琛ュ厖鏉跨骇缁撴灉锛氬悓涓€ bitstream 鍦?COM7 涓婂畬鎴愬叡浜攣淇濇姢鐨?UART loader锛屾敹鍒?`XINGSHU_BOOT_V1 READY`锛孋PU 鍚姩閾捐矾閫氳繃銆傚姞杞藉巻鍙?`ddr_performance/COREMARK.XBI` 鏃剁涓€鏉?DDR boot 鍛戒护琚嫆缁?瓒呮椂锛屾湭浜х敓 CoreMark/DDR PASS锛涜闀滃儚涓庡綋鍓?NPU=1 鏁村悎鍦板潃/鍗忚灏氭湭寤虹珛鍖归厤鍏崇郴锛屽洜姝?CoreMark 浠嶆爣璁颁负 PENDING锛屼笉鑳藉紩鐢?175 MHz CPU-only 鏁板瓧銆?

