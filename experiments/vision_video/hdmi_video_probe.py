"""Build a bounded read-only video DDR snapshot, retaining every board result."""
import hashlib
import importlib.util
import json
from pathlib import Path
import shutil
import subprocess

HERE=Path(__file__).resolve().parent
REPO=HERE.parents[1]
OUT=Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1/hdmi_video_probe_r1')
def sha(p):return hashlib.sha256(Path(p).read_bytes()).hexdigest()
def wsl(p):return '/mnt/a/'+Path(p).as_posix().split(':/',1)[1]

def main():
 OUT.mkdir(exist_ok=False)
 spec=importlib.util.spec_from_file_location('layout',REPO/'designs/v0.6.0-d750-175-camera-touch-integration/tools/build_soc_bringup.py')
 layout=importlib.util.module_from_spec(spec);spec.loader.exec_module(layout)
 for name,data in [('start.S',layout.START),('link.ld',layout.LINK)]:
  (OUT/name).write_text(data,encoding='ascii')
 for name in ['hdmi_video_probe.c','hdmi_osd_diagnostic.c']:shutil.copy2(HERE/name,OUT/name)
 commands=[['wsl','-d','Ubuntu-A','--','riscv64-unknown-elf-gcc','-march=rv32im_zicsr','-mabi=ilp32',
  '-O2','-ffreestanding','-fno-builtin','-nostdlib','-mno-relax','-msmall-data-limit=0','-Wl,--no-relax',
  '-T',wsl(OUT/'link.ld'),wsl(OUT/'start.S'),wsl(OUT/'hdmi_video_probe.c'),'-lgcc','-o',wsl(OUT/'probe.elf')],
  ['wsl','-d','Ubuntu-A','--','riscv64-unknown-elf-objcopy','-O','binary',wsl(OUT/'probe.elf'),wsl(OUT/'probe.bin')]]
 for i,command in enumerate(commands):
  with (OUT/('build%d.log'%i)).open('wb') as log:
   result=subprocess.run(command,stdout=log,stderr=subprocess.STDOUT,timeout=60)
  assert result.returncode==0,'Stop at first firmware build failure'
 image=(OUT/'probe.bin').read_bytes();assert len(image)<0xd000
 source=(HERE/'hdmi_video_probe_remote.py').read_text()
 source=source.replace("FIRMWARE_HEX = ''",'FIRMWARE_HEX = '+repr(image.hex()),1)
 source=source.replace("FIRMWARE_SHA = ''",'FIRMWARE_SHA = '+repr(sha(OUT/'probe.bin')),1)
 (OUT/'board_remote.py').write_text(source,encoding='utf-8')
 row=dict(status='BUILT_READ_ONLY_VIDEO_SNAPSHOT_NOT_BOARD_PASS',bytes=len(image),sha256=sha(OUT/'probe.bin'),commands=commands,
  scope='72 cold video pixel samples only; no video DDR writes, NPU start, JTAG, FPGA reset or network send',
  cache_contract='First CPU video reads since RC2 configuration; all previous RC2 firmware touched only SRAM/MMIO or uncached 0x90020000. No 0x800/0x900 alias assumption and no fence-as-invalidate claim.',
  sources={str(p):sha(p) for p in [HERE/'hdmi_video_probe.c',HERE/'hdmi_osd_diagnostic.c',HERE/'hdmi_video_probe_remote.py']})
 (OUT/'BUILD.json').write_text(json.dumps(row,indent=2)+'\n',encoding='utf-8')
 print(json.dumps(row,indent=2))

if __name__=='__main__':main()
