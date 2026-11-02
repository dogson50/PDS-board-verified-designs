# 当前：真实图像非零框→CPU→HDMI，随后连续摄像头推理

## 已继承的可靠状态

分支`feat/d750-soc-p125-c10-integration`，接班提交`bb6aecd`，接班时工作区干净。旧会话JSONL已按文件名定位（213769197B），有界读取最后600条，核对最后一次授权→实板PASS→本地提交；不复制会话入库。

CPU125/NPU50，保持位流SHA256 `39f00f93593ebde974316a585573b2cc1737592247355489450527edae13f32b`。三帧720p bank0/1/2全像素/CRC、commit及R0实板PASS。完整Graph74彩条单帧实板PASS：3169088B真实权重/Bias、4367段CPU读回CRC、零计算输出预载；74层CRC及六头1209600B逐字节一致，4371456000 MAC、实际post零框正确。原始49份远端文件本轮重新核对通过，见`../evidence/C10_RC2_NPU_FULL74_BOARD_20261102/board_r1/RESULT.json`。

活跃36505911周期约730.118ms，不是生产FPS。MIE关闭，不是ISR重入资格。所有历史板测授权已消耗；旧prefix成功/失败、600帧FAIL、冻结物理工程、CPU175 GUI63304保持。

## 已完成的离线准备

冻结真实图片原预处理逐字节匹配旧Golden；转换实际CAM0 RGB565、W0扩色、偶数XY采样、140像素letterbox及TILE4量化，重算目标Golden。独立INT64先核对原74层ACT/63层RAW/适用Quant，再生成目标74层输出。独立post先核对旧原图全部字段，新输入得到25候选/4框（3 person、1 bus）。

实际post RTL的8400位置、4725读命令、151200拍、全部计数/24个框字段一致。其实际记录经过固件共用辅助函数及原OSD RTL回放，全921600像素、8192绿色像素正确。14项辅助函数负向/数据响应检查及13项主机测试通过。DFL/NMS在FPGA内执行，CPU读取真实坐标提交OSD；主机仅发图像。

新RV32固件10312B、SHA `7b913f8393ebe0b39cf023c724f2fe5fa62c14af872ff79775eeb55958c5518a`，仅BUILD资格。Host mock、post-only RTL与OSD replay不是同次CPU/NPU仿真或BOARD；`expected_overlay.png`只是离线预期。

独立包：`A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1/npu_target_osd_20261102_r1/board_package`。Manifest SHA `6e9c11ccbf14060ab8588cacd17ca57f6bc2fba60e94c6e9cc8f6930ba45fd9e`，已上传新远端`C:/Users/xj_desktop/c10_npu_target_osd_20261102_r1/board_package`；全部文件及qualified runtime/sender/link SHA通过。旧Full74许可标志被拒绝。只读探针锁取得后释放、配置服务关闭，UART/JTAG/板写入均0。

证据`../evidence/C10_RC2_NPU_TARGET_OSD_20261102/OFFLINE.json`，包括源码、日志、SHA和预期图。默认unroll编译失败、CRLF/LF文本判据失败保留；最终未改post算术/Golden。

## 唯一当前阻塞

等待**新的单次非零框板测授权**：持真实锁核对设备/网卡/SHA，重装一次同一39f00f93易失镜像、下载10312B固件、发一个目标帧，核对74层CRC、六头逐字节、CPU真实四框、OSD帧边界ACK和稳定R0。预算600秒，首错即停、不重试、不写Flash/SD、不自动回滚；成功后仍须用户确认物理HDMI目标及框。

未获授权不运行：

```powershell
& 'C:/Users/黄诗鑫/AppData/Local/Programs/Python/Python38-32/python.exe' -B experiments/vision_video/board_remote_run.py experiments/vision_video/npu_target_remote_execute.py --label target_osd_board_20261102_r1 --budget 620
```

失败保留SRAM/CPU现场，关闭自己的串口/服务、释放锁。原39f00f93+9280B固件、旧RC2 fae3063e及V1 b4a55ebb恢复资产保持SHA，恢复配置另需授权。结束后用`video_diag_remote_postcheck.py`只读检查，再用`archive_npu_target.py collect-board`核对远端SHA、原始UART和六头，独立归档`board_r1/`。

## 后续与结束门槛

非零框实板通过并可显示后，复用V1 USB摄像头→CAM0采集传输，关闭Windows YuNet识别/画框；验证至少两帧不同图像rearm、真实框更新、HDMI移动，记录真实推理时间/有效FPS。连续测试另行准备、授权，不能沿用本单帧许可。

上游main只读复核仍`ad736a5ea126b0224f4c5ed36041dc438f7321cd`，与已审计无face checkpoint的树一致。最小缺件：真实checkpoint及类别/输入合同、INT8校准/量化尺度、兼容描述符/检测头布局、独立逐层/post Golden；不阻断COCO80验证。

结束门槛是真实NPU非零框实板证据并继续连续摄像头推理，当前未达。闭环前不提频、不增PE、不新架构、不PLL/Seed/P&R；不Push/Merge/Tag，不动冻结资产。闭环后才据逐层周期、DDR、MAC利用率、CoreMark和实际FPS制定性能恢复计划。
