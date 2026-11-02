"""Build firmware and test unchanged RC2 MMIO CDC/raster/OSD; no board access."""
from datetime import datetime
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import shutil
import subprocess

REPO = Path(__file__).resolve().parents[2]
HERE = Path(__file__).resolve().parent
BASE = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1')
OUT = BASE / 'hdmi_osd_diagnostic_r1'
SOURCE = BASE / 'rc2_hdmi_centered_r1/source'
BIN = Path('A:/modletech64_2020.4/win64')

def sha(path): return hashlib.sha256(Path(path).read_bytes()).hexdigest()
def wsl(path): return '/mnt/a/' + Path(path).as_posix().split(':/', 1)[1]

def main():
    OUT.mkdir(exist_ok=False)
    spec = importlib.util.spec_from_file_location('layout', REPO / 'designs/v0.6.0-d750-175-camera-touch-integration/tools/build_soc_bringup.py')
    layout = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(layout)
    for name,data in [('start.S',layout.START),('link.ld',layout.LINK)]:
        (OUT/name).write_text(data, encoding='ascii')
    shutil.copy2(HERE/'hdmi_osd_diagnostic.c',OUT/'diagnostic.c')
    shutil.copy2(HERE/'tb_hdmi_osd_diagnostic.sv',OUT/'tb_hdmi_osd_diagnostic.sv')
    steps=[]
    temporary=OUT/'tmp_ascii'
    temporary.mkdir()
    env=dict(os.environ,TEMP=str(temporary),TMP=str(temporary))
    def step(name,command,budget=60):
        with (OUT/(name+'.log')).open('wb') as log:
            result=subprocess.run(list(map(str,command)),cwd=OUT,stdout=log,stderr=subprocess.STDOUT,
                                  timeout=budget,env=env)
        row=dict(name=name,command=list(map(str,command)),exit_code=result.returncode,log_sha256=sha(OUT/(name+'.log')))
        steps.append(row)
        (OUT/'STEPS.json').write_text(json.dumps(steps,indent=2)+'\n',encoding='utf-8')
        if result.returncode:raise RuntimeError('Stop at first failure: '+name)
    step('firmware',['wsl','-d','Ubuntu-A','--','riscv64-unknown-elf-gcc','-march=rv32im_zicsr','-mabi=ilp32',
         '-O2','-ffreestanding','-fno-builtin','-nostdlib','-mno-relax','-msmall-data-limit=0','-Wl,--no-relax',
         '-T',wsl(OUT/'link.ld'),wsl(OUT/'start.S'),wsl(OUT/'diagnostic.c'),'-lgcc','-o',wsl(OUT/'diagnostic.elf')])
    step('image',['wsl','-d','Ubuntu-A','--','riscv64-unknown-elf-objcopy','-O','binary',wsl(OUT/'diagnostic.elf'),wsl(OUT/'diagnostic.bin')])
    assert (OUT/'diagnostic.bin').stat().st_size<0xd000
    step('library',[BIN/'vlib.exe','work'])
    modules=[SOURCE/name for name in ['async_fifo_gray.sv','axi_cdc_channel.sv','npu_mmio_cdc.sv','hdmi_readout.sv','vision_detection_osd.sv']]
    step('compile',[BIN/'vlog.exe','-sv',*modules,OUT/'tb_hdmi_osd_diagnostic.sv'])
    (OUT/'run.do').write_text('onerror {quit -f -code 2}\nonbreak {if {[file exists qualification.done]} {quit -f -code 0} else {quit -f -code 3}}\nrun -all\nquit -f -code 4\n',encoding='ascii')
    step('run',[BIN/'vsim.exe','-c','-onfinish','stop','-t','1ps','work.tb_hdmi_osd_diagnostic','-do',OUT/'run.do'],120)
    log=(OUT/'run.log').read_text(errors='replace')
    assert '** Fatal:' not in log and 'HDMI_OSD_DIAGNOSTIC_PASS active_pixels=921600 green=52736 writes=44' in log
    assert (OUT/'qualification.done').read_text().strip()=='HDMI_OSD_DIAGNOSTIC_PASS'
    result=dict(status='PASS_UNCHANGED_RC2_MMIO_CDC_RASTER_OSD_DIAGNOSTIC_PIXELS',
       at=datetime.now().astimezone().isoformat(),scope='SIM_ONLY: register BFM through real CDC, raster and OSD; no CPU/DDR/PHY/physical HDMI claim',
       firmware=dict(path=str(OUT/'diagnostic.bin'),bytes=(OUT/'diagnostic.bin').stat().st_size,sha256=sha(OUT/'diagnostic.bin')),
       source_sha256={str(p):sha(p) for p in modules+[HERE/'hdmi_osd_diagnostic.c',HERE/'tb_hdmi_osd_diagnostic.sv']},steps=steps)
    (OUT/'RESULT.json').write_text(json.dumps(result,indent=2)+'\n',encoding='utf-8')
    print(json.dumps(result,indent=2))

if __name__=='__main__':main()
