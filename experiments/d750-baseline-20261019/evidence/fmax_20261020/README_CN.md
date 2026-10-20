# D750 v0.4 Fmax 瀹為獙褰掓。锛?026-10-20锛?

鏈洰褰曚繚瀛?`feat/d750-l2-fmax` 鐨勭嫭绔嬪€欓€夎瘉鎹€傛墍鏈夌粨鏋滃潎鏉ヨ嚜 PDS 2025.2 鐨勭湡瀹?placement銆乺oute銆乺oute_optimize 鍜屽瑙?STA锛涙病鏈夋柊澧?false path 鎴?multicycle path銆俙estimated_mhz` 鏄叡浜?`soc_clk_170` setup 鎶ュ憡鎹㈢畻鍊硷紝涓嶈兘鍗曠嫭褰撲綔 CPU 鐙珛 Fmax锛屼篃涓嶈兘鏇夸唬 bitstream 鍜屽疄鏉块獙璇併€?

## 宸插畬鎴愮殑鐪熷疄瀹炵幇

| 鍊欓€?| 鐩爣鏃堕挓 | setup WNS | setup 浼扮畻棰戠巼 | 鍏ㄧ害鏉?| 鍒ゆ柇 |
|---|---:|---:|---:|---|---|
| `seed4-map` | 170 MHz | +181 ps | 175.3973 MHz | PASS | 褰撳墠 170 MHz 鐗╃悊鏈€浣筹紱浼樺娍涓昏鏉ヨ嚜 seed/甯冨眬 |
| `seed8-map` | 170 MHz | +179 ps | 175.3358 MHz | FAIL锛圖DR setup 鈭? ps锛?| 涓嶈兘浣滀负閮ㄧ讲鍊欓€?|
| `seed9-lut6d` | 170 MHz | +146 ps | 174.3271 MHz | PASS | 170 MHz 鍊欓€夛紱鍚?`logic_optimize_lut6d` |
| `real175-seed2-decon0-route-h20-10` | 175 MHz锛堢湡瀹?PLL锛?| +84 ps CPU / +15 ps 鍏ㄥ眬 | 177.611 MHz CPU | PASS | 褰撳墠鏈€楂橀鐜囬€氳繃鍊欓€夛紱瀹屾暣澶氳 STA 閫氳繃锛屽皻寰?FPGA 瀹炴澘澶嶆祴 |
| `target175-correct-seed9` | 175 MHz | 鈭?84 ps | 169.5405 MHz | FAIL | 175 MHz 璇婃柇澶辫触 |
| `target175-f128-lut6d-v2` | 175 MHz | 鈭?53 ps | 170.4363 MHz | FAIL | 鐩稿 fanout64 瀵圭収杩藉洖 31 ps锛屼粛澶辫触 |
| `target175-f128-seed4` | 175 MHz | 鈭?19 ps | 168.5404 MHz | FAIL | 鍚屼竴鏄犲皠涓?seed4 涓嶉€傚悎 175 MHz |
| `target175-f128-seed8` | 175 MHz | 鈭?6 ps | 174.2073 MHz | FAIL | 褰撳墠鏈€浣?175 MHz 璇婃柇锛涘悓涓€鏄犲皠銆乻eed8銆乨econgestion=1 |
| `target175-f128-seed9-lut6d` | 175 MHz | 鈭?43 ps | 167.8613 MHz | FAIL | seed9 鍔?LUT6D 鍙嶈€屾伓鍖?|
| `target175-f128-seed8-decon0` | 175 MHz | 鈭?0 ps | 172.8821 MHz | FAIL | decongestion=0 浣?seed8 鎭跺寲 |
| `target175-f128-seed7-decon0` | 175 MHz | 鈭?6 ps | 173.0017 MHz | FAIL | decongestion=0 瀵?seed7 涔熸湭閫氳繃 |
| `target175-f128-seed10` | 175 MHz | 鈭?5 ps | 172.1381 MHz | FAIL | seed10 鏈秴杩?seed8 |
| `target175-f128-seed11` | 175 MHz | 鈭?21 ps | 162.9910 MHz | FAIL | seed11 鏄庢樉鎭跺寲 |
| `target175-jalr-region` | 175 MHz | 鈭?21 ps | 165.6918 MHz | FAIL | 灞€閮ㄥ尯鍩熼攣瀹氫娇缁撴灉鎭跺寲锛屽凡姝㈡崯 |
| `target175-seed9` | 182.2917 MHz | 鈭?83 ps | 167.5385 MHz | FAIL | 鏃ф瘮渚嬮敊璇殑澶辫触璇婃柇锛屼笉鑳界畻 175 MHz |

`seed4-map` 鎶ュ憡 SHA256 涓?`9d09cb52028af7fb41fd2fc1f3faa6d0ef4d2a1cd02d9899766d48418767a56d`锛沗target175-f128-seed4` 鎶ュ憡 SHA256 涓?`9c8b1cc8afeb1d4230ff7e9caf129ad8ba4b71cccbc16023b98fb9f715503267`銆傛瘡涓€欓€夌洰褰曚腑鐨?`RESULT.json`銆乣timing.rtr.gz`銆丳&R 鏃ュ織鍜?`SHA256.json` 鍙嫭绔嬪鏍搞€?

PDS 鐨?`RefinePlacement Iteration` 鍚堟硶鑼冨洿鏄?10鈥?0锛涘皾璇?100 鍦ㄥ惎鍔ㄩ樁娈佃宸ュ叿鎷掔粷锛屾病鏈変骇鐢熷疄鐜扮粨鏋溿€?

## 缁煎悎蹇€熺瓫閫?

鏈疆鍦ㄥ畬鏁?P&R 鍓嶅苟琛岃窇浜嗕袱涓殧绂?generated-RTL 鍊欓€夛紝鍧囦互 fanout128銆乻eed4銆丩UT6D 閫夐」涓哄叡鍚屽熀绾匡細

| 鍊欓€?| 缁煎悎 setup WNS | 缁煎悎浼扮畻 Fmax | LUT | FF | 缁撹 |
|---|---:|---:|---:|---:|---|
| `rtl-jalr-csel-synth` | 鈭?85 ps | 162.1437 MHz | 24978 | 28675 | 姣?fanout128 鍩虹嚎 167.1023 MHz 鏇村樊锛屾鎹?|
| `rtl-load-dup-synth` | 鈭?02 ps | 167.1023 MHz | 24906 | 29060 | 鎶ュ憡 SHA 涓庡熀绾垮畬鍏ㄤ竴鑷达紝澶嶅埗瀵勫瓨鍣ㄨ缁煎悎鍚告敹 |
| `rtl-load-dup-keep-synth` | 鈭?02 ps | 167.1023 MHz | 24906 | 29060 | 鍔?`keep` 鍚庝粛涓庡熀绾块€愬瓧涓€鑷达紝缁х画姝㈡崯 |

JALR 8/24 浣?carry-select 闇€瑕佹洿澶氶€昏緫涓旀病鏈夌患鍚堟敹鐩婏紱load 鏁版嵁鍚岃竟娌垮鍒舵病鏈夋敼鍙樼綉琛ㄣ€備袱鑰呴兘娌℃湁杩涘叆瀹屾暣 P&R銆?

## 鍏抽敭璺緞瑙ｉ噴

175 MHz fanout128/LUT6D 璺緞浠?`d2el_cache_data_q` 缁?L1D load 杩斿洖銆佸啓鍥?鏃佽矾銆丷S1 閫夋嫨鍒?`d2el_jalr_target_q`锛?2 绾ч€昏緫锛宭ogic 绾?2.301 ns銆乺oute 绾?3.000 ns銆傛渶澶у崟娈佃矾鐢辩害 1.026 ns锛岃鏄庡綋鍓嶄富瑕侀棶棰樻槸 load-to-JALR 鏃佽矾鐨勭墿鐞嗚窛绂诲拰鎷ュ锛屽崟绾敼鍐欏姞娉曞櫒涓嶈冻浠ヨ拷鍥?317 ps 鐨?170鈫?80 MHz 鍛ㄦ湡宸€?

## 175 MHz 鍊欓€変笌鍔熻兘浠跨湡

`real175-seed2-decon0-route-h20-10` 浣跨敤鐪熷疄 `125 / 5 脳 42 / 6 = 175 MHz` PLL锛宺oute-opt 鍚?CPU setup WNS 涓?`+84 ps`锛屽叏灞€鏈€灏?setup/hold 涓?`+15/+8 ps`锛屽畬鏁村瑙?STA 涓?`All Constraints Met`銆傚搴?bitstream SHA256 涓?`3ed5eb78f6299e6759d26742ea4a6b84cdc6d808a352cdbb091a0aca0f078ac3`銆?

ModelSim 鍐荤粨 RTL 鍥炲綊宸插畬鎴愶紝褰掓。浜庡€欓€夌洰褰曠殑 `functional-sim/`锛歱erformance 涓?validation 鍧囬€氳繃锛屽懆鏈熴€丆RC銆丆oreMark 缁熻涓庡熀绾?`exact_match=true`銆侺2 鍛戒腑鐜囦粛涓?performance `106/366 = 22.45763%`銆乿alidation `82/366 = 18.30357%`锛屾病鏈夋敼鍠勩€?

杩欓噷鐨勪豢鐪熻寖鍥存槸 CPU/L1/L2/AXI + behavioral DDR锛屼笉鍖呭惈鐗╃悊 DDR PHY锛涘叡浜澘鍗″皻鏈繛鎺ワ紝鍥犳涓嶈兘鎶婅缁撴灉鍐欐垚 FPGA 瀹炴祴绋冲畾杩愯銆?

## 缁撹涓庝笅涓€姝?

褰撳墠宸茬粡鏈変竴涓湡瀹?175 MHz PLL銆佸畬鏁?P&R/澶氳 STA 閫氳繃涓斿姛鑳藉洖褰掍竴鑷寸殑閮ㄧ讲鍊欓€夛紱180 MHz 灏氭湭閫氳繃锛屼篃娌℃湁瀹炴澘璇佹嵁銆備笅涓€姝ヤ紭鍏堣幏鍙栧叡浜澘鍗¤繛鎺ワ紝鎵ц鏄撳け JTAG 涓嬭浇銆?75 MHz 鏃堕挓璁℃暟銆丅oot銆丏DR stress 鍜?CoreMark锛涢殢鍚庝互璇?routed database 涓鸿捣鐐圭敓鎴愮湡瀹?180 MHz PLL/FDC锛屽厛鍋?180 MHz seed/route-opt 绛涢€夛紝鍐嶅喅瀹氭槸鍚﹁繘鍏?RTL 娴佹按绾挎敼鍔ㄣ€侺2 浼樺寲缁х画鍥寸粫 miss 鍦板潃瑙勫緥銆乫ill 绛夊緟鍜?AXI 渚涙暟寮€灞曘€?

## 鏈€鏂板€欓€?

See [REAL175_PASS_20261020.md](REAL175_PASS_20261020.md) for the real 175 MHz PLL, route-opt closure, bitstream hash, simulation boundary, and board-validation status.

## EQ8 180 MHz 物理优化（2026-10-20）

`rtl-rdphys-eq8-180-seed3` 将 late equality compare 分成四个 8 位 XOR reduction，真实 P&R 的 CPU setup WNS 为 `-151 ps`，全局 `soc_clk_170` WNS 为 `-122 ps`，估算频率为 `172.4276 MHz`，180 MHz 约束未通过。ModelSim performance/validation 均与基线 exact match，L2 仍为 `106/366` 和 `82/366`。EQ4、EQ16、JALR compare、加法寄存器保留和跨 lane 旁路复制筛选均已止损。

详见 [EQ8_180_ANALYSIS_20261020.md](EQ8_180_ANALYSIS_20261020.md) 和 [EQ8_180_RESULTS.json](EQ8_180_RESULTS.json)。该候选没有 180 MHz bitstream，也没有实板验证，下一步应集中处理 lane0 writeback 到 lane1 JALR 的物理旁路路径。

## JALR 高半字局部加法实验（2026-10-21）

`rtl-rdphys-jalrhi-180-seed3` 保留完整 JALR 目标状态，仅将 lane1 高半字误预测比较拆成低半字进位加高半字加法。ModelSim 编译、performance、validation 均与 EQ8 exact match；PDS shell 当前不可用，尚未产生新的综合或 P&R 结论。

详见 [JALRHI_180_ANALYSIS_20261021.md](JALRHI_180_ANALYSIS_20261021.md) 和 [JALRHI_180_RESULTS.json](JALRHI_180_RESULTS.json)。
